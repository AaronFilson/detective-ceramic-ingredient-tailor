# frozen_string_literal: true

require "faraday"
require "json"
require "rgeo/geo_json"

module Clients
  class MacrostratClient
    class Error < StandardError; end

    class HttpError < Error
      attr_reader :status

      def initialize(message, status:)
        @status = status
        super(message)
      end
    end

    class NetworkError < Error; end

    BASE_URL = "https://macrostrat.org"
    ENDPOINT_PATH = "/api/v2/geologic_units/map"
    DEFAULT_OPEN_TIMEOUT = 5
    DEFAULT_TIMEOUT = 10
    DEFAULT_MAX_RETRIES = 2
    MAP_SCALE_RANK = {
      "large" => 0,
      "medium" => 1,
      "small" => 2,
      "tiny" => 3
    }.freeze
    RETRYABLE_STATUSES = [ 429, *(500..599) ].freeze
    RETRYABLE_EXCEPTIONS = [
      Faraday::TimeoutError,
      Faraday::ConnectionFailed,
      Faraday::SSLError,
      Timeout::Error,
      Errno::ECONNRESET,
      Errno::ECONNREFUSED,
      SocketError
    ].freeze

    def self.lookup(lat:, lng:, force_refresh: false, material_category: nil, **options)
      new(**options).lookup(lat: lat, lng: lng, force_refresh: force_refresh, material_category: material_category)
    end

    def self.lookup!(lat:, lng:, force_refresh: false, material_category: nil, **options)
      new(**options).lookup!(lat: lat, lng: lng, force_refresh: force_refresh, material_category: material_category)
    end

    def initialize(
      connection: nil,
      open_timeout: DEFAULT_OPEN_TIMEOUT,
      timeout: DEFAULT_TIMEOUT,
      max_retries: DEFAULT_MAX_RETRIES,
      retry_delay: default_retry_delay,
      logger: Rails.logger
    )
      @connection = connection
      @open_timeout = open_timeout
      @timeout = timeout
      @max_retries = max_retries
      @retry_delay = retry_delay.to_f
      @logger = logger
    end

    def lookup(lat:, lng:, force_refresh: false, material_category: nil)
      lookup!(lat: lat, lng: lng, force_refresh: force_refresh, material_category: material_category)
    rescue Error => e
      @logger&.warn("[Clients::MacrostratClient] lookup failed for (#{lat}, #{lng}): #{e.message}")
      nil
    end

    def lookup!(lat:, lng:, force_refresh: false, material_category: nil)
      lat_f, lng_f = validate_coordinates!(lat, lng)

      unless force_refresh
        cached = find_cached_unit(lat_f, lng_f, material_category: material_category)
        return cached if cached
      end

      payload = fetch_payload(lat_f, lng_f)
      covering, fallback = extract_unit_candidates(payload, lat_f, lng_f)

      if covering.any?
        persisted = covering.map { |item| upsert_geologic_unit(item) }
        return select_best_unit(persisted, material_category)
      end

      return nil unless fallback

      upsert_geologic_unit(fallback)
    end

    private

    def default_retry_delay
      Rails.env.test? ? 0.0 : 0.5
    end

    def geo_factory
      @geo_factory ||= RGeo::Cartesian.preferred_factory(srid: 4326)
    end

    def validate_coordinates!(lat, lng)
      lat_f = parse_coordinate(lat)
      lng_f = parse_coordinate(lng)

      if lat_f.nil? || lng_f.nil? || !lat_f.between?(-90.0, 90.0) || !lng_f.between?(-180.0, 180.0)
        raise Error, "Invalid coordinates: lat=#{lat.inspect}, lng=#{lng.inspect}"
      end

      [ lat_f, lng_f ]
    end

    def parse_coordinate(value)
      return nil if value.nil? || (value.is_a?(String) && value.strip.empty?)

      num = Float(value)
      return nil if num.nan? || num.infinite?

      num
    rescue ArgumentError, TypeError
      nil
    end

    def find_cached_unit(lat, lng, material_category: nil)
      units = GeologicUnit
        .where(
          "boundary IS NOT NULL AND ST_Covers(ST_MakeValid(boundary), ST_SetSRID(ST_MakePoint(?, ?), 4326))",
          lng,
          lat
        )
        .order(Arel.sql("ST_Area(boundary::geography) ASC"), updated_at: :desc)
        .to_a
      return nil if units.empty?
      return nil if units.all? do |u|
        %w[small tiny].include?(u.map_scale.to_s.downcase) &&
          !(u.lithology.is_a?(Hash) && u.lithology["provider_code"].present?)
      end

      select_best_unit(units, material_category)
    end

    def select_best_unit(units, material_category)
      return nil if units.empty?

      cat = material_category.to_s
      units.each_with_index.min_by do |unit, area_rank|
        category_rank = case cat
        when "wild_clay"
          unit.quaternary_surficial? ? 0 : 1
        when "crushed_rock"
          unit.pre_quaternary_bedrock? ? 0 : 1
        else
          0
        end
        scale_rank = MAP_SCALE_RANK.fetch(unit.map_scale.to_s.downcase, 2)
        [ category_rank, scale_rank, area_rank ]
      end.first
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

    def fetch_payload(lat, lng)
      attempts = 0

      begin
        attempts += 1
        response = connection.get(ENDPOINT_PATH, { lat: lat, lng: lng, format: "geojson" })

        if response.status >= 200 && response.status < 300
          return parse_json!(response.body)
        end

        if retryable_status?(response.status) && attempts <= @max_retries
          sleep_backoff(attempts)
          raise RetryableStatusError, "HTTP #{response.status}"
        end

        raise HttpError.new(
          "Macrostrat API returned HTTP #{response.status}",
          status: response.status
        )
      rescue RetryableStatusError
        retry
      rescue *RETRYABLE_EXCEPTIONS => e
        if attempts <= @max_retries
          sleep_backoff(attempts)
          retry
        end

        raise NetworkError, "Macrostrat API network error after #{attempts} attempt(s): #{e.class}: #{e.message}"
      rescue Faraday::Error => e
        raise NetworkError, "Macrostrat API request failed: #{e.class}: #{e.message}"
      end
    end

    class RetryableStatusError < StandardError; end

    def retryable_status?(status)
      RETRYABLE_STATUSES.include?(status)
    end

    def sleep_backoff(attempt)
      return unless @retry_delay.positive?

      Kernel.sleep(@retry_delay * (2**(attempt - 1)))
    end

    def parse_json!(body)
      return {} if body.nil? || body.to_s.strip.empty?

      JSON.parse(body.to_s)
    rescue JSON::ParserError => e
      raise Error, "Invalid JSON from Macrostrat API: #{e.message}"
    end

    def extract_unit_candidates(payload, lat, lng)
      candidates = extract_candidates(payload)
      return [ [], nil ] if candidates.empty?

      parsed = candidates.filter_map { |candidate| normalize_candidate(candidate) }
      return [ [], nil ] if parsed.empty?

      point = geo_factory.point(lng, lat)
      covering = parsed
        .select { |item| item[:boundary] && geometry_covers_point?(item[:boundary], point) }
        .sort_by { |item| safe_geometry_area(item[:boundary]) }

      fallback = parsed.find { |item| item[:boundary].present? } || parsed.first
      [ covering, fallback ]
    end

    def safe_geometry_area(boundary)
      boundary.area
    rescue RGeo::Error::RGeoError, NoMethodError
      fallback_geometry_area(boundary)
    end

    def fallback_geometry_area(geometry)
      case geometry
      when RGeo::Feature::Polygon
        polygon_planar_area(geometry)
      when RGeo::Feature::MultiPolygon
        geometry.sum { |poly| polygon_planar_area(poly) }
      else
        Float::INFINITY
      end
    end

    def polygon_planar_area(polygon)
      outer = ring_planar_area(polygon.exterior_ring)
      holes = polygon.interior_rings.sum { |ring| ring_planar_area(ring) }
      (outer - holes).abs
    end

    def ring_planar_area(ring)
      pts = ring.points
      return 0.0 if pts.length < 3

      sum = 0.0
      (0...(pts.length - 1)).each do |i|
        sum += (pts[i].x * pts[i + 1].y) - (pts[i + 1].x * pts[i].y)
      end
      sum.abs / 2.0
    end

    def extract_candidates(payload)
      case payload
      when Hash
        if geojson_feature_collection?(payload)
          Array(payload["features"]).select { |f| f.is_a?(Hash) }
        elsif payload["type"] == "Feature"
          [ payload ]
        elsif payload.dig("success", "data").is_a?(Hash) && geojson_feature_collection?(payload.dig("success", "data"))
          Array(payload.dig("success", "data", "features")).select { |f| f.is_a?(Hash) }
        elsif payload.dig("success", "data").is_a?(Array)
          payload.dig("success", "data").select { |u| u.is_a?(Hash) }
        elsif payload["data"].is_a?(Array)
          payload["data"].select { |u| u.is_a?(Hash) }
        else
          []
        end
      when Array
        payload.select { |u| u.is_a?(Hash) }
      else
        []
      end
    end

    def geojson_feature_collection?(hash)
      hash["type"] == "FeatureCollection" && hash["features"].is_a?(Array)
    end

    def normalize_candidate(candidate)
      if candidate["type"] == "Feature" || candidate["properties"].is_a?(Hash)
        props = candidate["properties"].is_a?(Hash) ? candidate["properties"] : {}
        raw_geom = candidate["geometry"]
      else
        props = candidate
        raw_geom = candidate["geometry"] || candidate["geom"]
      end

      map_id = parse_integer(props["map_id"] || props["unit_id"])
      return nil unless map_id

      {
        macrostrat_id: map_id,
        name: present_string(props["name"]),
        strat_name: present_string(props["strat_name"]),
        age: extract_age(props),
        map_scale: present_string(props["scale"])&.downcase,
        b_age_ma: parse_age_ma(props["b_age"]),
        t_age_ma: parse_age_ma(props["t_age"]),
        source_id: parse_integer(props["source_id"]),
        lithology: build_lithology(props),
        boundary: decode_geometry(raw_geom)
      }
    end

    def parse_age_ma(value)
      return nil if value.nil? || (value.is_a?(String) && value.strip.empty?)

      num = Float(value)
      return nil if num.nan? || num.infinite? || num.negative?

      num.round(4)
    rescue ArgumentError, TypeError
      nil
    end

    def parse_integer(value)
      return value if value.is_a?(Integer)
      return nil if value.nil?

      str = value.to_s.strip
      return nil if str.empty?

      Integer(str, 10)
    rescue ArgumentError, TypeError
      nil
    end

    def present_string(value)
      str = value.to_s.strip
      return nil if str.empty? || str.casecmp("none").zero?

      str
    end

    def extract_age(props)
      direct = present_string(props["age"])
      return direct if direct

      interval = [ present_string(props["b_int_name"]), present_string(props["t_int_name"]) ].compact.uniq
      interval.empty? ? nil : interval.join(" - ")
    end

    def build_lithology(props)
      raw_lith = present_string(props["lith"])
      liths = props["liths"]
      liths = nil if liths.respond_to?(:empty?) && liths.empty?
      descrip = present_string(props["descrip"])
      color = present_string(props["color"])
      refs = props["refs"]
      refs = nil if refs.respond_to?(:empty?) && refs.empty?

      {
        "raw" => raw_lith,
        "liths" => liths,
        "descrip" => descrip,
        "color" => color,
        "refs" => refs,
        "ref_title" => present_string(props["ref_title"]),
        "ref_authors" => present_string(props["ref_authors"]),
        "ref_year" => present_string(props["ref_year"]),
        "ref_source" => present_string(props["ref_source"]),
        "isbn_doi" => present_string(props["isbn_doi"]),
        "b_int_name" => present_string(props["b_int_name"]),
        "t_int_name" => present_string(props["t_int_name"])
      }.compact
    end

    def decode_geometry(raw_geom)
      return nil if raw_geom.nil?

      geom_obj =
        if raw_geom.is_a?(String)
          trimmed = raw_geom.strip
          return nil if trimmed.empty?

          if trimmed.start_with?("{")
            JSON.parse(trimmed)
          else
            return RGeo::WKRep::WKTParser.new(geo_factory, support_ewkt: true).parse(trimmed)
          end
        else
          raw_geom
        end

      decoded = RGeo::GeoJSON.decode(geom_obj, geo_factory: geo_factory)
      return nil if decoded.nil? || (decoded.respond_to?(:empty?) && decoded.empty?)

      decoded
    rescue JSON::ParserError, RGeo::Error::RGeoError, TypeError, ArgumentError => e
      @logger&.warn("[Clients::MacrostratClient] geometry decode failed: #{e.class}: #{e.message}")
      nil
    end

    def geometry_covers_point?(boundary, point)
      boundary.contains?(point) || boundary.intersects?(point)
    rescue RGeo::Error::RGeoError
      fallback_geometry_covers_point?(boundary, point)
    end

    def fallback_geometry_covers_point?(geometry, point)
      case geometry
      when RGeo::Feature::Polygon
        polygon_covers_point?(geometry, point)
      when RGeo::Feature::MultiPolygon
        geometry.any? { |poly| polygon_covers_point?(poly, point) }
      else
        false
      end
    end

    def polygon_covers_point?(polygon, point)
      return false unless ring_contains_point?(polygon.exterior_ring, point.x, point.y)

      polygon.interior_rings.none? { |hole| ring_contains_point?(hole, point.x, point.y) }
    end

    def ring_contains_point?(ring, x, y)
      pts = ring.points
      return false if pts.length < 3

      inside = false
      (0...(pts.length - 1)).each do |i|
        x1 = pts[i].x
        y1 = pts[i].y
        x2 = pts[i + 1].x
        y2 = pts[i + 1].y

        if (y1 > y) != (y2 > y)
          x_intersect = ((x2 - x1) * (y - y1) / (y2 - y1)) + x1
          inside = !inside if x <= x_intersect
        end
      end
      inside
    end

    def upsert_geologic_unit(data)
      unit = GeologicUnit.find_or_initialize_by(macrostrat_id: data[:macrostrat_id])
      apply_unit_attributes(unit, data)
      unit.save!
      unit
    rescue ActiveRecord::RecordNotUnique
      unit = GeologicUnit.find_by!(macrostrat_id: data[:macrostrat_id])
      apply_unit_attributes(unit, data)
      unit.save!
      unit
    end

    def apply_unit_attributes(unit, data)
      unit.name = data[:name] if data[:name].present? || unit.new_record?
      unit.strat_name = data[:strat_name] if data[:strat_name].present? || unit.new_record?
      unit.age = data[:age] if data[:age].present? || unit.new_record?
      unit.map_scale = data[:map_scale] if data[:map_scale].present? || unit.new_record?
      unit.b_age_ma = data[:b_age_ma] if !data[:b_age_ma].nil? || unit.new_record?
      unit.t_age_ma = data[:t_age_ma] if !data[:t_age_ma].nil? || unit.new_record?
      unit.source_id = data[:source_id] if !data[:source_id].nil? || unit.new_record?
      unit.lithology = data[:lithology] if data[:lithology].present? || unit.new_record?
      unit.boundary = data[:boundary] if data[:boundary].present?
    end
  end
end
