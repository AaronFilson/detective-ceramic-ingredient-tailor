# frozen_string_literal: true

require "faraday"
require "json"

module Clients
  # Queries the keyless global OpenStreetMap Overpass API (`https://overpass-api.de/api/interpreter`)
  # for ceramic-relevant quarries, clay pits, kaolin works, pegmatite mines, and stone pits
  # across Canada, UK/Ireland, DACH (Germany/Austria/Switzerland), Australia, New Zealand,
  # South Africa, Japan, and worldwide.
  class OverpassQuarryClient
    class Error < StandardError; end

    BASE_URL = "https://overpass-api.de"
    ENDPOINT_PATH = "/api/interpreter"
    OVERPASS_MIRRORS = [
      { base_url: "https://overpass-api.de", path: "/api/interpreter" },
      { base_url: "https://overpass.private.coffee", path: "/api/interpreter" },
      { base_url: "https://maps.mail.ru", path: "/osm/tools/overpass/api/interpreter" }
    ].map(&:freeze).freeze
    SOURCE_NAME = "osm_overpass"
    DEFAULT_RADIUS_KM = 50.0
    MAX_QUERY_RADIUS_KM = 60.0
    DEFAULT_MAX_FEATURES = 50
    OVERPASS_ELEMENT_LIMIT = 250
    DEFAULT_OPEN_TIMEOUT = 5
    DEFAULT_TIMEOUT = 14
    DEFAULT_MAX_RETRIES = 1
    RETRYABLE_STATUSES = [ 429, *(500..599) ].freeze

    # Multilingual OSM resource/name keyword mapping (English, German/DACH, Nordic SV/NO/DA/FI, Dutch NL, Japanese, Korean)
    MULTILINGUAL_COMMODITY_PATTERNS = [
      [ /(?:kaolin\w*|kaoliini|china[\s_-]*clay|porzellanerde|カオリン|고령토|백토)/i, "Kaolin" ],
      [ /(?:ball[\s_-]*clay|木節|蛙目|gairome|kibushi)/i, "Ball Clay" ],
      [ /(?:fire[\s_-]*clay|eldfast[\s_-]*lera|ildfast[\s_-]*leire|schamotte|chamotte|내화점토)/i, "Fire Clay" ],
      [ /(?:bentonit\w*|montmorillonit\w*|smectit\w*)/i, "Bentonite" ],
      [ /(?:halloysit\w*)/i, "Kaolin" ],
      [ /(?:\b(?:clay|brick[\s_-]*earth|marl|ton|tongrube|lehm|mergel|lera|lergrav|leire|leirgrav|ler|lergrav|savi|klei|kleigroeve|leem)\b|粘土|陶土|점토|옹기토)/i, "Clay" ],
      [ /(?:porcelain[\s_-]*stone|cornwall[\s_-]*stone|china[\s_-]*stone|陶石|도석|izumiyama|amakusa)/i, "Feldspar" ],
      [ /(?:feldspar|feldspat|fältspat|feltspat|maasälpä|veldspaat|pegmatit\w*|nepheline|syenit\w*|anorthosit\w*|albit\w*|orthoclas\w*|microclin\w*|長石|珪長石|장석)/i, "Feldspar" ],
      [ /(?:lithium|spodumen\w*|petalit\w*|lepidolit\w*)/i, "Lithium" ],
      [ /(?:quartz\w*|silica|quarz\w*|kvarts\w*|kvartsi|kwarts|kieselsäure|flint|chert|珪石|石英|규석|석영)/i, "Quartz" ],
      [ /(?:dolomit\w*|dolomiitti|苦灰石|백운석)/i, "Dolomite" ],
      [ /(?:limestone|chalk|marble|calcite|kalkstein|kalk|kreide|marmor|kalksten|kalkkikivi|kalksteen|krijt|石灰\w*|석회석)/i, "Limestone" ],
      [ /(?:talc|soapstone|steatit\w*|speckstein|talk\w*|täljsten|kleberstein|vuolukivi|pyrophyllit\w*|滑石|蝋石|활석|납석)/i, "Talc" ],
      [ /(?:wollastonit\w*|wollastoniitti)/i, "Wollastonite" ],
      [ /(?:magnesit\w*)/i, "Magnesite" ],
      [ /(?:basalt\w*|diabas\w*|andesit\w*|玄武岩|安山岩|현무암)/i, "Basalt" ],
      [ /(?:granit\w*|graniitti|granodiorit\w*|rapakivi|larvikit\w*|rhyolit\w*|aplit\w*|花崗岩|流紋岩|화강암)/i, "Granite" ],
      [ /(?:pumic\w*|perlit\w*|tuff|trass|bims\w*|scoria|軽石|凝灰岩|부석)/i, "Pumice" ],
      [ /(?:\b(?:iron|hematit\w*|magnetit\w*|ochre|limonit\w*|eisen\w*|järn\w*|jern\w*|rauta)\b|鉄|철광)/i, "Iron" ],
      [ /(?:mangan\w*|pyrolusit\w*)/i, "Manganese" ],
      [ /(?:\b(?:copper|chalcopyrit\w*|kupfer|koppar|kobber|kupari)\b|銅|동광)/i, "Copper" ],
      [ /(?:cobalt|kobalt|koboltti)/i, "Cobalt" ],
      [ /(?:barit\w*|baryt\w*|schwerspat)/i, "Barite" ],
      [ /(?:fluorit\w*|fluorspar|flussspat|flusspat|蛍石|형석)/i, "Fluorite" ],
      [ /(?:\b(?:tin|cassiterit\w*|zinn|tenn)\b|錫)/i, "Tin" ]
    ].freeze

    EXCLUDED_NON_CERAMIC_RESOURCES = /\A(?:coal|lignite|peat|oil|gas|uranium|salt|halite|asphalt|bitumen)\z/i

    def self.search_nearby(lat:, lng:, radius_km: DEFAULT_RADIUS_KM, force_refresh: false, **options)
      new(**options).search_nearby(lat: lat, lng: lng, radius_km: radius_km, force_refresh: force_refresh)
    end

    def initialize(
      connection: nil,
      open_timeout: DEFAULT_OPEN_TIMEOUT,
      timeout: DEFAULT_TIMEOUT,
      max_retries: DEFAULT_MAX_RETRIES,
      max_features: DEFAULT_MAX_FEATURES,
      logger: Rails.logger
    )
      @connection = connection
      @open_timeout = open_timeout
      @timeout = timeout
      @max_retries = max_retries
      @max_features = [ max_features.to_i, 1 ].max
      @logger = logger
    end

    def search_nearby(lat:, lng:, radius_km: DEFAULT_RADIUS_KM, force_refresh: false)
      lat_f = Float(lat)
      lng_f = Float(lng)
      return [] unless lat_f.between?(-90.0, 90.0) && lng_f.between?(-180.0, 180.0)

      effective_km = Float(radius_km).clamp(1.0, MAX_QUERY_RADIUS_KM)

      unless force_refresh
        cached = MineralOccurrence
          .by_source(SOURCE_NAME)
          .within_radius(lat_f, lng_f, effective_km * 1000.0)
          .ordered_by_distance(lat_f, lng_f)
        return cached.to_a if cached.exists?
      end

      payload = post_overpass_query(build_query(lat_f, lng_f, effective_km))
      elements = payload.is_a?(Hash) ? Array(payload["elements"]) : []
      return [] if elements.empty?

      candidates = elements.filter_map { |el| normalize_element(el) }
      return [] if candidates.empty?

      prioritized = candidates
        .sort_by { |c| [ -c[:relevance_score], squared_distance(lat_f, lng_f, c[:latitude], c[:longitude]) ] }
        .first(@max_features)

      prioritized.map { |item| upsert_occurrence(item) }
    rescue StandardError => e
      @logger&.warn("[Clients::OverpassQuarryClient] search_nearby failed for (#{lat}, #{lng}): #{e.class}: #{e.message}")
      []
    end

    private

    class RetryableStatusError < StandardError; end

    def connection(base_url = BASE_URL)
      return @connection if @connection

      Faraday.new(url: base_url) do |f|
        f.options.open_timeout = @open_timeout
        f.options.timeout = @timeout
        f.headers["Accept"] = "application/json"
        f.headers["User-Agent"] = "DCITailor/1.0 (+https://dci-tailor.glazecalcapp.com)"
        f.adapter Faraday.default_adapter
      end
    end

    def build_query(lat, lng, radius_km)
      radius_m = (radius_km * 1000.0).round
      coord_clause = format("around:%d,%.5f,%.5f", radius_m, lat, lng)
      non_bulk = '["resource"!~"^(coal|lignite|peat|oil|gas|uranium|salt|halite|asphalt|bitumen|gravel|sand|aggregate)$",i]'
      <<~OVERPASS
        [out:json][timeout:12];
        (
          nwr["landuse"="quarry"]["resource"]#{non_bulk}(#{coord_clause});
          nwr["landuse"="quarry"]["name"]#{non_bulk}(#{coord_clause});
          nwr["historic"="mine"]#{non_bulk}(#{coord_clause});
          nwr["industrial"="mine"]#{non_bulk}(#{coord_clause});
        );
        out center tags #{OVERPASS_ELEMENT_LIMIT};
      OVERPASS
    end

    def post_overpass_query(query)
      mirrors = @connection ? [ { base_url: BASE_URL, path: ENDPOINT_PATH } ] : OVERPASS_MIRRORS
      last_error = nil

      mirrors.each do |mirror|
        attempts = 0
        begin
          attempts += 1
          response = connection(mirror[:base_url]).post(mirror[:path]) do |req|
            req.headers["Content-Type"] = "application/x-www-form-urlencoded"
            req.body = URI.encode_www_form(data: query)
          end

          if response.status >= 200 && response.status < 300
            body = response.body.to_s.strip
            return body.empty? ? {} : JSON.parse(body)
          end

          if RETRYABLE_STATUSES.include?(response.status) && attempts <= @max_retries
            raise RetryableStatusError, "HTTP #{response.status}"
          end

          last_error = Error.new("Overpass API HTTP #{response.status} (#{mirror[:base_url]})")
        rescue RetryableStatusError
          retry
        rescue Faraday::Error => e
          retry if attempts <= @max_retries
          last_error = Error.new("#{mirror[:base_url]}: #{e.message}")
        end
      end

      raise(last_error || Error.new("All Overpass mirrors failed"))
    end

    def normalize_element(el)
      return nil unless el.is_a?(Hash)

      osm_type = el["type"].to_s.strip
      osm_id = el["id"].to_s.strip
      return nil if osm_type.empty? || osm_id.empty?

      lat = parse_coord(el["lat"] || el.dig("center", "lat"))
      lng = parse_coord(el["lon"] || el.dig("center", "lon"))
      return nil unless lat&.between?(-90.0, 90.0) && lng&.between?(-180.0, 180.0)

      tags = el["tags"].is_a?(Hash) ? el["tags"] : {}
      raw_resource = tags["resource"].to_s.strip
      return nil if raw_resource.present? && raw_resource.match?(EXCLUDED_NON_CERAMIC_RESOURCES)

      commodities = extract_commodities(tags)
      name = extract_name(tags, commodities, osm_id)
      return nil if name.nil?
      return nil if commodities.empty? && !ceramic_name_hint?(name)

      commodities = [ "Stone" ] if commodities.empty?
      minerals = extract_minerals(tags, commodities)
      deposit_type = infer_deposit_type(tags, commodities)

      dev_stat = if tags["disused:landuse"] == "quarry" || tags["abandoned:landuse"] == "quarry" || tags["historic"] == "mine"
        "Historic / Disused"
      else
        "Mapped Quarry / Pit"
      end

      {
        external_id: "#{osm_type}/#{osm_id}",
        name: name,
        latitude: lat,
        longitude: lng,
        commodities: commodities,
        minerals: minerals,
        deposit_type: deposit_type,
        relevance_score: commodities.count { |c| c != "Stone" } + (tags["name:en"].present? || tags["name"].present? ? 1 : 0),
        raw_metadata: {
          "osm_type" => osm_type,
          "osm_id" => osm_id,
          "resource" => raw_resource.presence,
          "operator" => tags["operator"].to_s.strip.presence,
          "dev_stat" => dev_stat,
          "oper_type" => tags["historic"] == "mine" ? "Mine / Adit" : "Surface Quarry",
          "wikidata" => tags["wikidata"].to_s.strip.presence,
          "url" => "https://www.openstreetmap.org/#{osm_type}/#{osm_id}"
        }.compact
      }
    end

    def extract_commodities(tags)
      haystack = [
        tags["resource"],
        tags["product"],
        tags["mineral"],
        tags["geology"],
        tags["name:en"],
        tags["name"],
        tags["description"]
      ].compact.join(" ; ")

      matched = MULTILINGUAL_COMMODITY_PATTERNS.filter_map do |pattern, label|
        label if haystack.match?(pattern)
      end

      if tags["resource"].present?
        tags["resource"].to_s.split(/[;,\/]+/).each do |token|
          clean = token.strip.tr("_", " ")
          next if clean.empty? || clean.match?(EXCLUDED_NON_CERAMIC_RESOURCES)
          next if clean.casecmp("aggregate").zero? || clean.casecmp("gravel").zero? || clean.casecmp("sand").zero?

          matched << clean.titleize
        end
      end

      matched.uniq
    end

    def extract_minerals(tags, commodities)
      raw = [ tags["mineral"], tags["geology"] ].compact.flat_map { |v| v.to_s.split(/[;,\/]+/) }.map(&:strip).reject(&:empty?)
      inferred = []
      inferred << "Kaolinite" if commodities.include?("Kaolin")
      inferred << "Quartz" if commodities.include?("Quartz")
      inferred << "Potassium Feldspar" if commodities.include?("Feldspar")
      inferred << "Calcite" if commodities.include?("Limestone")
      inferred << "Dolomite" if commodities.include?("Dolomite")
      (raw + inferred).uniq
    end

    def extract_name(tags, commodities, osm_id)
      en = tags["name:en"].to_s.strip.presence
      local = tags["name"].to_s.strip.presence
      if en && local && en != local
        "#{en} (#{local})"
      elsif en || local
        en || local
      elsif commodities.any?
        "#{commodities.first} Quarry (OSM ##{osm_id})"
      end
    end

    def ceramic_name_hint?(name)
      MULTILINGUAL_COMMODITY_PATTERNS.any? { |pattern, _| name.match?(pattern) }
    end

    def infer_deposit_type(tags, commodities)
      return "Kaolin / China Clay Pit" if commodities.include?("Kaolin")
      return "Plastic Clay / Marl Pit" if (commodities & [ "Clay", "Ball Clay", "Fire Clay" ]).any?
      return "Pegmatite / Feldspar Quarry" if (commodities & [ "Feldspar", "Lithium" ]).any?
      return "Carbonate Quarry" if (commodities & [ "Limestone", "Dolomite" ]).any?
      return "Igneous / Volcanic Stone Quarry" if (commodities & [ "Basalt", "Granite", "Pumice" ]).any?
      return "Historic Mineral Working" if tags["historic"] == "mine"

      "Industrial Mineral Quarry"
    end

    def parse_coord(val)
      return nil if val.nil?

      Float(val)
    rescue ArgumentError, TypeError
      nil
    end

    def squared_distance(lat1, lng1, lat2, lng2)
      ((lat1 - lat2)**2) + ((lng1 - lng2)**2)
    end

    def upsert_occurrence(data)
      record = MineralOccurrence.find_or_initialize_by(
        source: SOURCE_NAME,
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
      record = MineralOccurrence.find_by!(source: SOURCE_NAME, external_id: data[:external_id])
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
