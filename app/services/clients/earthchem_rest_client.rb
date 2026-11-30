# frozen_string_literal: true

require "faraday"
require "json"

module Clients
  # Queries the public EarthChem / PetDB REST API (`https://api.earthchem.org`)
  # for published whole-rock oxide analyses within a geographic bounding box,
  # persisting QA-screened, normalized `ReferenceAssay` records (`source: "earthchem"`).
  class EarthchemRestClient
    class Error < StandardError; end

    BASE_URL = "https://api.earthchem.org"
    ENDPOINT_PATH = "/petdb/v1/samples"
    SOURCE_NAME = "earthchem"
    DEFAULT_LIMIT = 80
    DEFAULT_OPEN_TIMEOUT = 4
    DEFAULT_TIMEOUT = 10
    FE_TO_FE2O3_FACTOR = 1.11134
    MIN_POSITIVE_MAJOR_OXIDES = 5
    MIN_RAW_CLOSURE_PCT = 95.0
    MAX_RAW_CLOSURE_PCT = 103.0

    NON_IRON_MAJOR_KEYS = {
      "sio2" => "SiO2",
      "al2o3" => "Al2O3",
      "cao" => "CaO",
      "mgo" => "MgO",
      "na2o" => "Na2O",
      "k2o" => "K2O",
      "tio2" => "TiO2",
      "p2o5" => "P2O5",
      "mno" => "MnO",
      "loi" => "LOI"
    }.freeze

    MINOR_OXIDE_KEYS = {
      "bao" => "BaO",
      "sro" => "SrO",
      "zro2" => "ZrO2",
      "cr2o3" => "Cr2O3",
      "nio" => "NiO",
      "zno" => "ZnO",
      "li2o" => "Li2O",
      "b2o3" => "B2O3",
      "so3" => "SO3",
      "f" => "F"
    }.freeze

    def self.sync_bbox(bbox:, limit: DEFAULT_LIMIT, **options)
      new(**options).sync_bbox(bbox: bbox, limit: limit)
    end

    def initialize(
      connection: nil,
      open_timeout: DEFAULT_OPEN_TIMEOUT,
      timeout: DEFAULT_TIMEOUT,
      logger: Rails.logger
    )
      @connection = connection
      @open_timeout = open_timeout
      @timeout = timeout
      @logger = logger
    end

    def sync_bbox(bbox:, limit: DEFAULT_LIMIT)
      min_lat = Float(bbox.fetch(:min_lat))
      max_lat = Float(bbox.fetch(:max_lat))
      min_lng = Float(bbox.fetch(:min_lng))
      max_lng = Float(bbox.fetch(:max_lng))

      payload = fetch_json(
        north: max_lat.round(4),
        south: min_lat.round(4),
        east: max_lng.round(4),
        west: min_lng.round(4),
        limit: limit
      )
      records = extract_records(payload)
      return 0 if records.empty?

      imported = 0
      records.each do |rec|
        imported += 1 if upsert_sample(rec)
      end
      imported
    rescue StandardError => e
      @logger&.warn("[Clients::EarthchemRestClient] sync_bbox skipped: #{e.class}: #{e.message}")
      0
    end

    private

    def connection
      @connection ||= Faraday.new(url: BASE_URL) do |f|
        f.options.open_timeout = @open_timeout
        f.options.timeout = @timeout
        f.headers["Accept"] = "application/json, application/geo+json"
        f.headers["User-Agent"] = "DCITailor/1.0 (+https://dci-tailor.glazecalcapp.com)"
        f.adapter Faraday.default_adapter
      end
    end

    def fetch_json(params)
      resp = connection.get(ENDPOINT_PATH, params)
      return nil unless resp.status >= 200 && resp.status < 300

      body = resp.body.to_s.strip
      body.empty? ? nil : JSON.parse(body)
    end

    def extract_records(payload)
      case payload
      when Hash
        if payload["features"].is_a?(Array)
          payload["features"].select { |f| f.is_a?(Hash) }
        elsif payload["data"].is_a?(Array)
          payload["data"].select { |f| f.is_a?(Hash) }
        elsif payload["samples"].is_a?(Array)
          payload["samples"].select { |f| f.is_a?(Hash) }
        else
          []
        end
      when Array
        payload.select { |f| f.is_a?(Hash) }
      else
        []
      end
    end

    def upsert_sample(raw)
      props = raw["properties"].is_a?(Hash) ? raw["properties"] : raw
      down = props.transform_keys { |k| k.to_s.strip.downcase }
      coords = raw.dig("geometry", "coordinates")

      lat = parse_num(down["latitude"] || down["lat"]) || (coords.is_a?(Array) ? parse_num(coords[1]) : nil)
      lng = parse_num(down["longitude"] || down["lon"] || down["lng"]) || (coords.is_a?(Array) ? parse_num(coords[0]) : nil)
      return false unless lat&.between?(-90.0, 90.0) && lng&.between?(-180.0, 180.0)
      return false if lat.abs < 1e-4 && lng.abs < 1e-4

      ext_id = (down["igsn"] || down["sample_id"] || down["sample_num"] || down["id"] || raw["id"]).to_s.strip
      return false if ext_id.empty?

      raw_oxides, minor_oxides = extract_oxides(props, down)
      return false if raw_oxides["SiO2"].to_f <= 5.0 || raw_oxides["Al2O3"].to_f <= 0.1

      positive_majors = (CeramicOxides::KEYS - [ "LOI" ]).count { |k| raw_oxides[k].to_f.positive? }
      return false if positive_majors < MIN_POSITIVE_MAJOR_OXIDES

      qa_check = Chemistry::AnalyticalQaService.call(raw_oxides: raw_oxides, minor_oxides: minor_oxides)
      return false unless qa_check.raw_sum_pct.between?(MIN_RAW_CLOSURE_PCT, MAX_RAW_CLOSURE_PCT)

      non_volatile_minor_sum = minor_oxides.slice(*Chemistry::UmfCalculator::MINOR_FIRED_OXIDES).values.sum(&:to_f)
      target_sum = non_volatile_minor_sum >= 0.5 ? (100.0 - non_volatile_minor_sum).clamp(10.0, 100.0) : 100.0
      normalized_oxides = CeramicOxides.normalize(raw_oxides, target_sum: target_sum)
      return false if normalized_oxides.nil?

      rock_type = (down["rock_type"] || down["rock_name"] || down["taxon"] || down["material"] || "igneous_rock")
        .to_s.strip.downcase.gsub(/[^a-z0-9]+/, "_").gsub(/\A_|_\z/, "").presence || "igneous_rock"

      record = ReferenceAssay.find_or_initialize_by(source: SOURCE_NAME, external_id: ext_id)
      record.rock_type = rock_type
      record.sample_media = "rock"
      record.location = Geolocatable.factory.point(lng, lat)
      record.oxides = normalized_oxides
      record.minor_oxides = minor_oxides
      record.raw_metadata = {
        "sample_title" => (down["sample_name"] || down["sample_id"] || ext_id).to_s.strip,
        "locality" => (down["locality"] || down["location_name"] || down["tectonic_setting"]).to_s.strip.presence,
        "igsn" => down["igsn"].to_s.strip.presence,
        "doi" => (down["doi"] || down["citation_doi"]).to_s.strip.presence,
        "citation" => (down["citation"] || down["reference"]).to_s.strip.presence,
        "analysis_method" => (down["method"] || down["analytical_method"] || "XRF").to_s.strip,
        "raw_analytical_sum_pct" => qa_check.raw_sum_pct,
        "analytical_sum_qa" => qa_check.status.to_s
      }.compact
      record.save!
      true
    rescue StandardError => e
      @logger&.warn("[Clients::EarthchemRestClient] skipped record: #{e.class}: #{e.message}")
      false
    end

    def extract_oxides(props, down)
      nested_chem = props["chemistry"] || props["oxides"]
      chem_down = nested_chem.is_a?(Hash) ? nested_chem.transform_keys { |k| k.to_s.strip.downcase } : {}
      merged = down.merge(chem_down)

      oxides = {}
      NON_IRON_MAJOR_KEYS.each do |raw_key, std_key|
        val = parse_num(merged[raw_key] || merged["#{raw_key}_wt_pct"] || merged["#{raw_key}_pct"])
        oxides[std_key] = val.round(3) if val && val >= 0.0 && oxides[std_key].nil?
      end

      # Exact iron oxide hierarchy: Fe2O3T > FeOT * 1.11134 > Fe2O3 (ferric) + FeO (ferrous) * 1.11134
      # Never let fe2o3 = 0.0 mask a positive feot / feo!
      fe2o3t = parse_num(merged["fe2o3t"] || merged["fe2o3_tot"] || merged["fe2o3_total"] || merged["fe2o3t_wt_pct"] || merged["fe2o3t_pct"])
      feot = parse_num(merged["feot"] || merged["feo_tot"] || merged["feo_total"] || merged["feot_wt_pct"] || merged["feot_pct"])
      fe2o3_ferric = parse_num(merged["fe2o3"] || merged["fe2o3_wt_pct"] || merged["fe2o3_pct"])
      feo_ferrous = parse_num(merged["feo"] || merged["feo_wt_pct"] || merged["feo_pct"])

      if fe2o3t&.positive?
        oxides["Fe2O3"] = fe2o3t.round(3)
      elsif feot&.positive?
        oxides["Fe2O3"] = (feot * FE_TO_FE2O3_FACTOR).round(3)
      elsif (fe2o3_ferric && fe2o3_ferric >= 0.0) || (feo_ferrous && feo_ferrous >= 0.0)
        combined = [ fe2o3_ferric.to_f, 0.0 ].max + ([ feo_ferrous.to_f, 0.0 ].max * FE_TO_FE2O3_FACTOR)
        oxides["Fe2O3"] = combined.round(3)
      end

      if oxides["LOI"].nil?
        water = parse_num(merged["h2o_plus"] || merged["h2o_tot"] || merged["h2o"])
        co2 = parse_num(merged["co2"])
        if (water && water >= 0.0) || (co2 && co2 >= 0.0)
          oxides["LOI"] = ([ water.to_f, 0.0 ].max + [ co2.to_f, 0.0 ].max).round(3)
        end
      end

      minor = {}
      MINOR_OXIDE_KEYS.each do |raw_key, std_key|
        val = parse_num(merged[raw_key] || merged["#{raw_key}_wt_pct"] || merged["#{raw_key}_pct"])
        minor[std_key] = val.round(4) if val&.positive?
      end

      [ oxides, minor ]
    end

    def parse_num(val)
      return nil if val.nil? || (val.is_a?(String) && val.strip.empty?)

      num = Float(val)
      num.finite? ? num : nil
    rescue ArgumentError, TypeError
      nil
    end
  end
end
