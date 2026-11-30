# frozen_string_literal: true

require "faraday"
require "json"
require "rgeo/geo_json"

module Clients
  # Queries the global MERIT-Hydro / MERIT-Basins watershed delineation service
  # (`https://mghydro.com/app/watershed_api`) covering terrestrial latitudes
  # -60°..+85° (Canada, UK/Ireland, DACH, Australia, New Zealand, South Africa,
  # Japan, etc.) when an alluvial wild clay sample falls outside USGS NLDI coverage.
  class MeritWatershedClient
    class Error < StandardError; end

    BASE_URL = "https://mghydro.com"
    ENDPOINT_PATH = "/app/watershed_api"
    DEFAULT_OPEN_TIMEOUT = 4
    DEFAULT_TIMEOUT = 10
    DEFAULT_MAX_RETRIES = 1
    RETRYABLE_STATUSES = [ 429, *(500..599) ].freeze
    EARTH_RADIUS_KM = 6371.0088

    def self.supported_coordinates?(lat, lng)
      return false unless lat.is_a?(Numeric) && lng.is_a?(Numeric)

      la = lat.to_f
      ln = lng.to_f
      return false unless la.finite? && ln.finite?

      la.between?(-60.0, 85.0) && ln.between?(-180.0, 180.0)
    end

    def self.lookup(lat:, lng:, **options)
      new(**options).lookup(lat: lat, lng: lng)
    end

    def initialize(
      connection: nil,
      open_timeout: DEFAULT_OPEN_TIMEOUT,
      timeout: DEFAULT_TIMEOUT,
      max_retries: DEFAULT_MAX_RETRIES,
      precision: "high",
      logger: Rails.logger
    )
      @connection = connection
      @open_timeout = open_timeout
      @timeout = timeout
      @max_retries = max_retries
      @precision = precision
      @logger = logger
    end

    def lookup(lat:, lng:)
      lat_f = Float(lat)
      lng_f = Float(lng)
      return nil unless self.class.supported_coordinates?(lat_f, lng_f)

      payload = get_json(
        ENDPOINT_PATH,
        {
          lat: lat_f.round(5),
          lng: lng_f.round(5),
          precision: @precision,
          simplify: "true"
        }
      )
      boundary, props = extract_watershed_geometry_and_props(payload)
      return nil if boundary.nil?

      basin_id = extract_basin_id(props, lat_f, lng_f)
      area_sq_km = extract_area_sq_km(props, boundary)

      Clients::UsgsNldiClient::BasinResult.new(
        comid: basin_id,
        boundary: boundary,
        metadata: {
          "source" => "merit_hydro",
          "provider" => "MERIT-Hydro Global Watersheds",
          "comid" => basin_id,
          "gnis_name" => (props["river_name"] || props["name"] || props["basin_name"]).to_s.strip.presence,
          "area_sq_km" => area_sq_km,
          "fetched_at" => Time.current.utc.iso8601
        }.compact
      )
    rescue StandardError => e
      @logger&.warn("[Clients::MeritWatershedClient] lookup failed for (#{lat}, #{lng}): #{e.class}: #{e.message}")
      nil
    end

    private

    class RetryableStatusError < StandardError; end

    def geo_factory
      @geo_factory ||= RGeo::Cartesian.preferred_factory(srid: 4326)
    end

    def connection
      @connection ||= Faraday.new(url: BASE_URL) do |f|
        f.options.open_timeout = @open_timeout
        f.options.timeout = @timeout
        f.headers["Accept"] = "application/json, application/geo+json"
        f.headers["User-Agent"] = "DCITailor/1.0 (+https://dci-tailor.glazecalcapp.com)"
        f.adapter Faraday.default_adapter
      end
    end

    def get_json(path, params)
      attempts = 0
      begin
        attempts += 1
        response = connection.get(path, params)
        if response.status >= 200 && response.status < 300
          body = response.body.to_s.strip
          return body.empty? ? {} : JSON.parse(body)
        end

        if RETRYABLE_STATUSES.include?(response.status) && attempts <= @max_retries
          raise RetryableStatusError, "HTTP #{response.status}"
        end

        raise Error, "MERIT-Hydro watershed HTTP #{response.status}"
      rescue RetryableStatusError
        retry
      rescue Faraday::Error => e
        retry if attempts <= @max_retries
        raise Error, e.message
      end
    end

    def extract_watershed_geometry_and_props(payload)
      return [ nil, {} ] unless payload.is_a?(Hash)

      props = {}
      raw_geom = if payload["type"] == "FeatureCollection" && payload["features"].is_a?(Array)
        feat = payload["features"].find do |f|
          f.is_a?(Hash) && f["geometry"].is_a?(Hash) &&
            %w[Polygon MultiPolygon].include?(f.dig("geometry", "type").to_s)
        end
        props = feat["properties"] if feat && feat["properties"].is_a?(Hash)
        feat && feat["geometry"]
      elsif payload["type"] == "Feature"
        props = payload["properties"] if payload["properties"].is_a?(Hash)
        payload["geometry"]
      elsif payload["coordinates"].is_a?(Array)
        payload
      end
      return [ nil, props ] unless raw_geom.is_a?(Hash)

      decoded = RGeo::GeoJSON.decode(raw_geom, geo_factory: geo_factory)
      return [ nil, props ] if decoded.nil? || (decoded.respond_to?(:empty?) && decoded.empty?)

      case decoded
      when RGeo::Feature::Polygon, RGeo::Feature::MultiPolygon
        [ decoded, props ]
      else
        [ nil, props ]
      end
    end

    def extract_basin_id(props, lat, lng)
      explicit = props["comid"] || props["hybas_id"] || props["basin_id"] || props["id"]
      return "MERIT-#{explicit}" if explicit.present?

      format("MERIT-%.3f,%.3f", lat, lng)
    end

    def extract_area_sq_km(props, boundary)
      explicit = props["area_sq_km"] || props["area_km2"] || props["uparea"] || props["area"]
      if explicit.present?
        val = Float(explicit) rescue nil
        return val.round(1) if val && val.positive?
      end

      approx = approximate_polygon_area_sq_km(boundary)
      approx.positive? ? approx.round(1) : nil
    end

    def approximate_polygon_area_sq_km(geometry)
      case geometry
      when RGeo::Feature::Polygon
        ring_spherical_area_sq_km(geometry.exterior_ring) -
          geometry.interior_rings.sum { |r| ring_spherical_area_sq_km(r) }
      when RGeo::Feature::MultiPolygon
        geometry.sum { |poly| approximate_polygon_area_sq_km(poly) }
      else
        0.0
      end
    rescue StandardError
      0.0
    end

    def ring_spherical_area_sq_km(ring)
      pts = ring.points.to_a
      return 0.0 if pts.length < 3

      pts << pts.first if pts.first.x != pts.last.x || pts.first.y != pts.last.y
      return 0.0 if pts.length < 4

      rad = Math::PI / 180.0
      sum = 0.0
      (0...(pts.length - 1)).each do |i|
        lon1 = pts[i].x * rad
        lat1 = pts[i].y * rad
        lon2 = pts[i + 1].x * rad
        lat2 = pts[i + 1].y * rad
        dlon = lon2 - lon1
        dlon -= 2.0 * Math::PI if dlon > Math::PI
        dlon += 2.0 * Math::PI if dlon < -Math::PI
        sum += dlon * (2.0 + Math.sin(lat1) + Math.sin(lat2))
      end
      ((sum.abs * (EARTH_RADIUS_KM**2)) / 2.0)
    end
  end
end
