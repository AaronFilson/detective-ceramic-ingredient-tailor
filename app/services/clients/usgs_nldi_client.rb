# frozen_string_literal: true

require "faraday"
require "json"
require "rgeo/geo_json"

module Clients
  # Queries the public USGS Hydro Network-Linked Data Index (NLDI) REST API
  # (`https://api.water.usgs.gov/nldi`) to resolve the NHDPlusV2 reach COMID and
  # upstream drainage basin polygon for US alluvial wild clay samples so spatial
  # baseline estimation respects watershed divides rather than isotropic circles.
  class UsgsNldiClient
    class Error < StandardError; end

    BasinResult = Struct.new(:comid, :boundary, :metadata, keyword_init: true)

    BASE_URL = "https://api.water.usgs.gov"
    POSITION_PATH = "/nldi/linked-data/comid/position"
    BASIN_PATH_TEMPLATE = "/nldi/linked-data/comid/%s/basin"
    DEFAULT_OPEN_TIMEOUT = 4
    DEFAULT_TIMEOUT = 8
    DEFAULT_MAX_RETRIES = 1
    RETRYABLE_STATUSES = [ 429, *(500..599) ].freeze
    ALLUVIAL_SIGNAL_PATTERN = /\b(?:alluvi\w*|fluvial|floodplain|river|stream|creek|delta\w*|terrace|bottomland|valley\s+fill)\b/i

    def self.lookup(lat:, lng:, **options)
      new(**options).lookup(lat: lat, lng: lng)
    end

    def self.us_coordinates?(lat, lng)
      return false unless lat.is_a?(Numeric) && lng.is_a?(Numeric)

      la = lat.to_f
      ln = lng.to_f
      return false unless la.finite? && ln.finite?

      conus_coordinates?(la, ln) ||
        alaska_coordinates?(la, ln) ||
        (la.between?(18.8, 22.3) && ln.between?(-160.5, -154.7)) ||
        (la.between?(17.65, 18.6) && ln.between?(-67.4, -64.5))
    end

    def self.conus_coordinates?(la, ln)
      return false unless la.between?(24.45, 49.39) && ln.between?(-124.85, -66.93)

      # Exclude Canada along 49th parallel, Vancouver Island, Great Lakes, St. Lawrence & New Brunswick
      return false if ln <= -95.15 && la > 49.001
      return false if la.between?(48.30, 49.001) && ln.between?(-126.2, -123.26)
      return false if ln.between?(-95.15, -84.30) && la > 48.30
      return false if ln.between?(-84.30, -82.35) && la > 46.55
      return false if ln.between?(-82.35, -79.05) && la > 42.85
      return false if ln.between?(-79.05, -76.30) && la > 43.65
      return false if ln.between?(-76.30, -71.05) && la > 45.015
      return false if ln.between?(-71.05, -67.78) && la > 47.47
      return false if ln > -67.78 && la > 45.18

      # Exclude Mexico & Bahamas south of US border
      return false if ln < -114.8 && la < 32.53
      return false if ln.between?(-114.8, -108.2) && la < 31.33
      return false if ln.between?(-108.2, -103.0) && la < 28.95
      return false if ln.between?(-103.0, -99.2) && la < 27.60
      return false if ln.between?(-99.2, -97.0) && la < 25.84
      return false if ln.between?(-97.0, -84.0) && la < 28.90
      return false if ln > -79.95 && la < 27.50

      true
    end

    def self.alaska_coordinates?(la, ln)
      return false unless la.between?(51.2, 71.5) && ln.between?(-170.0, -130.0)
      return true if ln <= -141.0

      # SE Alaska Panhandle (exclude Haida Gwaii < 54.65°N and Yukon/BC interior > 59.5°N)
      la.between?(54.65, 59.5) && ln.between?(-141.0, -130.0)
    end

    def self.eligible_alluvial_sample?(sample)
      return false if sample.nil? || !sample.wild_clay?
      return false if sample.latitude.nil? || sample.longitude.nil?
      return false unless us_coordinates?(sample.latitude.to_f, sample.longitude.to_f)

      alluvial_sample_signals?(sample)
    end

    def self.eligible_global_alluvial_sample?(sample)
      return false if sample.nil? || !sample.wild_clay?
      return false if sample.latitude.nil? || sample.longitude.nil?

      la = sample.latitude.to_f
      ln = sample.longitude.to_f
      return false unless la.between?(-60.0, 85.0) && ln.between?(-180.0, 180.0)

      alluvial_sample_signals?(sample)
    end

    def self.alluvial_sample_signals?(sample)
      signals = [
        sample.title,
        sample.notes,
        sample.geologic_unit&.name,
        sample.geologic_unit&.strat_name,
        Array(sample.geologic_unit&.lithology_terms).join(" "),
        sample.soil_profile&.parent_material_kind,
        sample.soil_profile&.map_unit_name
      ].compact.join(" ")

      signals.match?(ALLUVIAL_SIGNAL_PATTERN)
    end

    def initialize(
      connection: nil,
      open_timeout: DEFAULT_OPEN_TIMEOUT,
      timeout: DEFAULT_TIMEOUT,
      max_retries: DEFAULT_MAX_RETRIES,
      logger: Rails.logger
    )
      @connection = connection
      @open_timeout = open_timeout
      @timeout = timeout
      @max_retries = max_retries
      @logger = logger
    end

    def lookup(lat:, lng:)
      lat_f = Float(lat)
      lng_f = Float(lng)
      return nil unless self.class.us_coordinates?(lat_f, lng_f)

      wkt = format("POINT(%.6f %.6f)", lng_f, lat_f)
      pos_payload = get_json(POSITION_PATH, { coords: wkt })
      comid, feature_props = extract_comid(pos_payload)
      return nil if comid.blank?

      basin_payload = get_json(format(BASIN_PATH_TEMPLATE, comid), {})
      boundary = extract_basin_geometry(basin_payload)
      return nil if boundary.nil?

      BasinResult.new(
        comid: comid.to_s,
        boundary: boundary,
        metadata: {
          "source" => "usgs_nldi",
          "comid" => comid.to_s,
          "gnis_name" => feature_props["gnis_name"].to_s.strip.presence || feature_props["name"].to_s.strip.presence,
          "fetched_at" => Time.current.utc.iso8601
        }.compact
      )
    rescue StandardError => e
      @logger&.warn("[Clients::UsgsNldiClient] lookup failed for (#{lat}, #{lng}): #{e.class}: #{e.message}")
      nil
    end

    private

    def geo_factory
      @geo_factory ||= RGeo::Cartesian.preferred_factory(srid: 4326)
    end

    def connection
      @connection ||= Faraday.new(url: BASE_URL) do |f|
        f.options.open_timeout = @open_timeout
        f.options.timeout = @timeout
        f.headers["Accept"] = "application/json"
        f.headers["User-Agent"] = "CeramicMaterialAssayPlatform/1.0"
        f.adapter Faraday.default_adapter
      end
    end

    class RetryableStatusError < StandardError; end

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

        raise Error, "USGS NLDI HTTP #{response.status}"
      rescue RetryableStatusError
        retry
      rescue Faraday::Error => e
        retry if attempts <= @max_retries
        raise Error, e.message
      end
    end

    def extract_comid(payload)
      features = payload.is_a?(Hash) ? Array(payload["features"]) : []
      first = features.find { |f| f.is_a?(Hash) && f["properties"].is_a?(Hash) }
      return [ nil, {} ] unless first

      props = first["properties"]
      raw_id = props["identifier"] || props["comid"]
      cleaned = raw_id.to_s.sub(/\Acomid[-\s:]*/i, "").strip
      return [ nil, {} ] unless cleaned.match?(/\A\d+\z/)

      [ cleaned, props ]
    end

    def extract_basin_geometry(payload)
      return nil unless payload.is_a?(Hash)

      raw_geom = if payload["type"] == "FeatureCollection" && payload["features"].is_a?(Array)
        feat = payload["features"].find { |f| f.is_a?(Hash) && f["geometry"].is_a?(Hash) }
        feat && feat["geometry"]
      elsif payload["type"] == "Feature"
        payload["geometry"]
      elsif payload["coordinates"].is_a?(Array)
        payload
      end
      return nil unless raw_geom.is_a?(Hash)

      decoded = RGeo::GeoJSON.decode(raw_geom, geo_factory: geo_factory)
      return nil if decoded.nil? || (decoded.respond_to?(:empty?) && decoded.empty?)

      case decoded
      when RGeo::Feature::Polygon, RGeo::Feature::MultiPolygon
        decoded
      end
    end
  end
end
