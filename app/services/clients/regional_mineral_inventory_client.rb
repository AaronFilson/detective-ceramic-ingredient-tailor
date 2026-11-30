# frozen_string_literal: true

require "faraday"
require "json"

module Clients
  # Queries authoritative sub-national and pan-European government mineral inventory
  # OGC WFS services for ceramic raw materials (kaolin, clay, fireclay, feldspar,
  # nepheline syenite, lithium pegmatites, quartz/silica, talc, wollastonite, carbonate):
  # - British Columbia Geological Survey `MINFILE` (DataBC GeoServer WFS, OGL-BC)
  # - EuroGeoSurveys `EGDI` / `Minerals4EU` & Nordic `NODD` harmonized WFS (CC-BY)
  class RegionalMineralInventoryClient
    class Error < StandardError; end

    BC_WFS_BASE_URL = "https://openmaps.gov.bc.ca"
    BC_WFS_PATH = "/geo/pub/wfs"
    BC_SOURCE_NAME = "bc_minfile"

    EGDI_WFS_BASE_URL = "https://data.geus.dk"
    EGDI_WFS_PATH = "/egdi/wfs"
    EGDI_SOURCE_NAME = "egdi_minerals4eu"

    DEFAULT_RADIUS_KM = 50.0
    MAX_RADIUS_KM = 150.0
    DEFAULT_MAX_FEATURES = 200
    DEFAULT_OPEN_TIMEOUT = 4
    DEFAULT_TIMEOUT = 10
    KM_PER_DEGREE_LAT = 111.32

    CERAMIC_COMMODITY_MATCHER = /\b(?:kaolin\w*|halloysit\w*|clay|fire[\s_-]*clay|ball[\s_-]*clay|bentonit\w*|feldspar|nepheline|syenit\w*|pegmatit\w*|lithium|spodumen\w*|petalit\w*|lepidolit\w*|silica|quartz\w*|talc|soapstone|steatit\w*|pyrophyllit\w*|wollastonit\w*|dolomit\w*|limestone|marble|chalk|magnesit\w*|pumic\w*|perlit\w*|zeolit\w*|basalt|granit\w*|anorthosit\w*|iron|ochre|mangan\w*|barit\w*|fluorit\w*)\b/i

    def self.bc_coordinates?(lat, lng)
      return false unless lat.is_a?(Numeric) && lng.is_a?(Numeric)

      la = lat.to_f
      ln = lng.to_f
      (la.between?(49.001, 60.0) && ln.between?(-139.1, -114.05)) ||
        (la.between?(48.30, 49.001) && ln.between?(-126.2, -123.28))
    end

    def self.europe_egdi_coordinates?(lat, lng)
      return false unless lat.is_a?(Numeric) && lng.is_a?(Numeric)

      lat.to_f.between?(34.5, 71.5) && lng.to_f.between?(-10.8, 31.6)
    end

    def self.supported_coordinates?(lat, lng)
      bc_coordinates?(lat, lng) || europe_egdi_coordinates?(lat, lng)
    end

    def self.search_nearby(lat:, lng:, radius_km: DEFAULT_RADIUS_KM, force_refresh: false, **options)
      new(**options).search_nearby(lat: lat, lng: lng, radius_km: radius_km, force_refresh: force_refresh)
    end

    def initialize(
      connection: nil,
      open_timeout: DEFAULT_OPEN_TIMEOUT,
      timeout: DEFAULT_TIMEOUT,
      max_features: DEFAULT_MAX_FEATURES,
      logger: Rails.logger
    )
      @connection = connection
      @open_timeout = open_timeout
      @timeout = timeout
      @max_features = [ max_features.to_i, 1 ].max
      @logger = logger
    end

    def search_nearby(lat:, lng:, radius_km: DEFAULT_RADIUS_KM, force_refresh: false)
      lat_f = Float(lat)
      lng_f = Float(lng)
      effective_km = Float(radius_km).clamp(1.0, MAX_RADIUS_KM)

      if self.class.bc_coordinates?(lat_f, lng_f)
        search_bc_minfile(lat_f, lng_f, effective_km, force_refresh: force_refresh)
      elsif self.class.europe_egdi_coordinates?(lat_f, lng_f)
        search_europe_egdi(lat_f, lng_f, effective_km, force_refresh: force_refresh)
      else
        []
      end
    rescue StandardError => e
      @logger&.warn("[Clients::RegionalMineralInventoryClient] search_nearby failed for (#{lat}, #{lng}): #{e.class}: #{e.message}")
      []
    end

    private

    def build_connection(base_url)
      return @connection if @connection

      Faraday.new(url: base_url) do |f|
        f.options.open_timeout = @open_timeout
        f.options.timeout = @timeout
        f.headers["Accept"] = "application/json, application/geo+json"
        f.headers["User-Agent"] = "DCITailor/1.0 (+https://dci-tailor.glazecalcapp.com)"
        f.adapter Faraday.default_adapter
      end
    end

    def get_json(base_url, path, params)
      resp = build_connection(base_url).get(path, params)
      return nil unless resp.status >= 200 && resp.status < 300

      body = resp.body.to_s.strip
      body.empty? ? nil : JSON.parse(body)
    end

    def compute_bbox(lat, lng, radius_km)
      lat_delta = radius_km / KM_PER_DEGREE_LAT
      cos_lat = [ Math.cos(lat * Math::PI / 180.0).abs, 0.01 ].max
      lng_delta = radius_km / (KM_PER_DEGREE_LAT * cos_lat)
      {
        min_lng: (lng - lng_delta).clamp(-180.0, 180.0).round(5),
        min_lat: (lat - lat_delta).clamp(-90.0, 90.0).round(5),
        max_lng: (lng + lng_delta).clamp(-180.0, 180.0).round(5),
        max_lat: (lat + lat_delta).clamp(-90.0, 90.0).round(5)
      }
    end

    def search_bc_minfile(lat, lng, radius_km, force_refresh:)
      unless force_refresh
        cached = MineralOccurrence.by_source(BC_SOURCE_NAME).within_radius(lat, lng, radius_km * 1000.0).ordered_by_distance(lat, lng)
        return cached.to_a if cached.exists?
      end

      bbox = compute_bbox(lat, lng, radius_km)
      payload = get_json(
        BC_WFS_BASE_URL,
        BC_WFS_PATH,
        {
          service: "WFS",
          version: "1.0.0",
          request: "GetFeature",
          typeName: "pub:WHSE_MINERAL_TENURE.MINFIL_MINERAL_FILE_SVW",
          srsName: "EPSG:4326",
          bbox: format("%.5f,%.5f,%.5f,%.5f,EPSG:4326", bbox[:min_lng], bbox[:min_lat], bbox[:max_lng], bbox[:max_lat]),
          maxFeatures: @max_features,
          outputFormat: "application/json"
        }
      )
      features = extract_features(payload)
      return [] if features.empty?

      candidates = features.filter_map { |feat| normalize_bc_feature(feat) }
      candidates.map { |item| upsert_occurrence(BC_SOURCE_NAME, item) }
    end

    def normalize_bc_feature(feat)
      props = (feat["properties"].is_a?(Hash) ? feat["properties"] : {}).transform_keys { |k| k.to_s.downcase }
      coords = extract_point(feat["geometry"])
      lat = parse_num(props["latitude"] || props["lat"]) || coords&.last
      lng = parse_num(props["longitude"] || props["lon"] || props["lng"]) || coords&.first
      return nil unless lat&.between?(-90.0, 90.0) && lng&.between?(-180.0, 180.0)

      minfile_no = present(props["minfile_number"] || props["minfil_no"] || props["id"] || feat["id"])
      name = present(props["name"] || props["property_name"] || props["deposit_name"])
      return nil if minfile_no.nil? || name.nil?

      raw_commods = split_tokens(
        props["commodities"],
        props["commodity_names"],
        props["commod_desc"],
        props["primary_commodities"],
        props["secondary_commodities"]
      )
      haystack = ([ name, props["deposit_type"], props["deposit_character"] ] + raw_commods).compact.join(" ; ")
      return nil unless haystack.match?(CERAMIC_COMMODITY_MATCHER)

      commodities = raw_commods.any? ? raw_commods.map(&:titleize).uniq : [ "Industrial Mineral" ]
      minerals = split_tokens(props["minerals"], props["significant_minerals"], props["associated_minerals"]).map(&:titleize)

      {
        external_id: minfile_no,
        name: name,
        latitude: lat,
        longitude: lng,
        commodities: commodities,
        minerals: minerals,
        deposit_type: present(props["deposit_type"] || props["deposit_class"] || "BC MINFILE Occurrence"),
        raw_metadata: {
          "minfile_number" => minfile_no,
          "dev_stat" => present(props["status_desc"] || props["status"]),
          "region" => "British Columbia, Canada",
          "url" => present(props["minfile_url"]) || "https://minfile.gov.bc.ca/Summary.aspx?minfilno=#{ERB::Util.url_encode(minfile_no)}"
        }.compact
      }
    end

    def search_europe_egdi(lat, lng, radius_km, force_refresh:)
      unless force_refresh
        cached = MineralOccurrence.by_source(EGDI_SOURCE_NAME).within_radius(lat, lng, radius_km * 1000.0).ordered_by_distance(lat, lng)
        return cached.to_a if cached.exists?
      end

      bbox = compute_bbox(lat, lng, radius_km)
      payload = get_json(
        EGDI_WFS_BASE_URL,
        EGDI_WFS_PATH,
        {
          service: "WFS",
          version: "2.0.0",
          request: "GetFeature",
          typeNames: "erml:MineralOccurrenceView",
          srsName: "CRS:84",
          bbox: format("%.5f,%.5f,%.5f,%.5f,CRS:84", bbox[:min_lng], bbox[:min_lat], bbox[:max_lng], bbox[:max_lat]),
          count: @max_features,
          outputFormat: "application/json",
          whoami: "dci-tailor@glazecalcapp.com"
        }
      )
      features = extract_features(payload)
      return [] if features.empty?

      candidates = features.filter_map { |feat| normalize_egdi_feature(feat) }
      candidates.map { |item| upsert_occurrence(EGDI_SOURCE_NAME, item) }
    end

    def normalize_egdi_feature(feat)
      props = (feat["properties"].is_a?(Hash) ? feat["properties"] : {}).transform_keys { |k| k.to_s.downcase }
      coords = extract_point(feat["geometry"])
      lat = parse_num(props["latitude"] || props["lat"]) || coords&.last
      lng = parse_num(props["longitude"] || props["lon"] || props["lng"]) || coords&.first
      return nil unless lat&.between?(-90.0, 90.0) && lng&.between?(-180.0, 180.0)

      ext_id = present(props["identifier"] || props["gml_id"] || props["id"] || feat["id"])
      name = present(props["name"] || props["site_name"] || props["deposit_name"])
      return nil if ext_id.nil? || name.nil?

      raw_commods = split_tokens(props["commodity"], props["commodities"], props["maincommodity"])
      haystack = ([ name, props["mineraldepositmodel"], props["type"] ] + raw_commods).compact.join(" ; ")
      return nil unless haystack.match?(CERAMIC_COMMODITY_MATCHER)

      commodities = raw_commods.any? ? raw_commods.map(&:titleize).uniq : [ "Industrial Mineral" ]
      minerals = split_tokens(props["mineralogy"], props["minerals"]).map(&:titleize)

      {
        external_id: ext_id,
        name: name,
        latitude: lat,
        longitude: lng,
        commodities: commodities,
        minerals: minerals,
        deposit_type: present(props["mineraldepositmodel"] || props["type"] || "EGDI / Minerals4EU Deposit"),
        raw_metadata: {
          "dev_stat" => present(props["status"] || props["endusepotential"]),
          "country" => present(props["country"] || props["adminarea"]),
          "url" => present(props["identifier_uri"] || props["uri"]) || "https://www.europe-geology.eu/"
        }.compact
      }
    end

    def extract_features(payload)
      return [] unless payload.is_a?(Hash)

      if payload["features"].is_a?(Array)
        payload["features"].select { |f| f.is_a?(Hash) }
      elsif payload["type"] == "Feature"
        [ payload ]
      else
        []
      end
    end

    def extract_point(geom)
      return nil unless geom.is_a?(Hash) && geom["coordinates"].is_a?(Array)

      c = geom["coordinates"]
      pair = c.first.is_a?(Array) ? (c.first.first.is_a?(Array) ? c.first.first : c.first) : c
      return nil unless pair.is_a?(Array) && pair.size >= 2

      lng = parse_num(pair[0])
      lat = parse_num(pair[1])
      lat && lng ? [ lng, lat ] : nil
    end

    def split_tokens(*values)
      values.compact.flat_map { |v| v.is_a?(Array) ? v : v.to_s.split(/[;,|\/]+/) }
        .map { |s| s.to_s.strip }
        .reject(&:empty?)
        .uniq
    end

    def parse_num(val)
      return nil if val.nil?

      num = Float(val)
      num.finite? ? num : nil
    rescue ArgumentError, TypeError
      nil
    end

    def present(val)
      str = val.to_s.strip
      str.empty? || str.casecmp("null").zero? || str.casecmp("unknown").zero? ? nil : str
    end

    def upsert_occurrence(source_name, data)
      record = MineralOccurrence.find_or_initialize_by(
        source: source_name,
        external_id: data[:external_id]
      )
      record.name = data[:name]
      record.commodities = data[:commodities]
      record.minerals = data[:minerals]
      record.deposit_type = data[:deposit_type]
      record.location = Geolocatable.factory.point(data[:longitude], data[:latitude])
      record.raw_metadata = data[:raw_metadata]
      record.save!
      record
    rescue ActiveRecord::RecordNotUnique
      record = MineralOccurrence.find_by!(source: source_name, external_id: data[:external_id])
      record.update!(
        name: data[:name],
        commodities: data[:commodities],
        minerals: data[:minerals],
        deposit_type: data[:deposit_type],
        location: Geolocatable.factory.point(data[:longitude], data[:latitude]),
        raw_metadata: data[:raw_metadata]
      )
      record
    end
  end
end
