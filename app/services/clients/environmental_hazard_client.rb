# frozen_string_literal: true

require "faraday"
require "json"

module Clients
  # Queries keyless public environmental hazard, cleanup, historic landfill, and
  # industrial land-use registries around a coordinate:
  # - US: EPA Cleanups in My Community (CIMC) FeatureServer (Superfund, RCRA, Brownfields)
  # - US: USGS USMIN MapServer (historic mines, shafts, tailings)
  # - UK (England): Environment Agency Historic Landfills WFS
  # - Global: OpenStreetMap Overpass API (landfills, brownfields, smelters, tailings ponds, wastewater, military)
  #
  # Always returns per-registry source status so a timeout or outage is never
  # misrepresented as "0 sites = clean soil".
  class EnvironmentalHazardClient
    Result = Struct.new(:lat, :lng, :radius_km, :sites, :sources_checked, keyword_init: true)

    EPA_CIMC_URL = "https://services.arcgis.com"
    EPA_CIMC_PATH = "/cJ9YHowT8TU7DUyn/arcgis/rest/services/Cleanups_in_my_Community_Sites/FeatureServer/0/query"

    USGS_USMIN_URL = "https://extract.wr.usgs.gov"
    USGS_USMIN_PATH = "/arcgis/rest/services/MineralsAndEnergy/USMIN/MapServer/0/query"

    UK_EA_LANDFILL_URL = "https://environment.data.gov.uk"
    UK_EA_LANDFILL_PATH = "/spatialdata/historic-landfill/wfs"

    OVERPASS_URL = "https://overpass-api.de"
    OVERPASS_PATH = "/api/interpreter"

    DEFAULT_RADIUS_KM = 5.0
    MIN_RADIUS_KM = 1.0
    MAX_RADIUS_KM = 15.0
    MAX_SITES = 60
    KM_PER_DEGREE_LAT = 111.32
    DEFAULT_OPEN_TIMEOUT = 4
    DEFAULT_TIMEOUT = 10
    CACHE_TTL = 12.hours

    CATEGORY_LABELS = {
      "superfund" => "EPA Superfund / NPL",
      "rcra_cleanup" => "RCRA Hazardous Waste Cleanup",
      "brownfield" => "Brownfield Site",
      "mine_tailings" => "Historic Mine / Tailings",
      "historic_landfill" => "Historic Landfill",
      "landfill" => "Landfill / Waste Disposal",
      "industrial_smelter" => "Heavy Industrial / Smelter / Chemical",
      "wastewater" => "Wastewater Treatment Plant",
      "military_range" => "Military / Firing Range"
    }.freeze

    def self.search_nearby(lat:, lng:, radius_km: DEFAULT_RADIUS_KM, use_cache: true, **options)
      new(**options).search_nearby(lat: lat, lng: lng, radius_km: radius_km, use_cache: use_cache)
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

    def search_nearby(lat:, lng:, radius_km: DEFAULT_RADIUS_KM, use_cache: true)
      lat_f = parse_coord(lat, -90.0, 90.0)
      lng_f = parse_coord(lng, -180.0, 180.0)
      raise ArgumentError, "Invalid coordinates" if lat_f.nil? || lng_f.nil?

      radius_f = parse_radius(radius_km)
      sites = []
      sources_checked = []

      if Locations::Directory.us_coordinates?(lat_f, lng_f)
        collect_provider(sites, sources_checked, "epa_cimc", "EPA Cleanups (Superfund / Brownfields / RCRA)", lat_f, lng_f, radius_f, use_cache) do
          fetch_epa_cimc(lat_f, lng_f, radius_f)
        end
        collect_provider(sites, sources_checked, "usgs_usmin", "USGS USMIN Historic Mines & Tailings", lat_f, lng_f, radius_f, use_cache) do
          fetch_usgs_usmin(lat_f, lng_f, radius_f)
        end
      end

      if Clients::InternationalGeologyClient.uk_coordinates?(lat_f, lng_f)
        collect_provider(sites, sources_checked, "uk_ea_landfill", "UK Environment Agency Historic Landfills", lat_f, lng_f, radius_f, use_cache) do
          fetch_uk_ea_landfills(lat_f, lng_f, radius_f)
        end
      end

      collect_provider(sites, sources_checked, "osm_overpass", "OpenStreetMap Landfills & Industrial Sites", lat_f, lng_f, radius_f, use_cache) do
        fetch_osm_hazards(lat_f, lng_f, radius_f)
      end

      deduped = deduplicate_and_sort(sites).first(MAX_SITES)

      Result.new(
        lat: lat_f,
        lng: lng_f,
        radius_km: radius_f,
        sites: deduped,
        sources_checked: sources_checked
      )
    end

    private

    def collect_provider(sites, sources_checked, key, label, lat, lng, radius_km, use_cache)
      cache_key = provider_cache_key(key, lat, lng, radius_km)
      cached = use_cache ? Rails.cache.read(cache_key) : nil
      if cached.is_a?(Hash) && cached[:source_status].is_a?(Hash)
        sites.concat(Array(cached[:sites]))
        sources_checked << cached[:source_status]
        return
      end

      found = yield
      status = found.empty? ? "empty" : "ok"
      source_status = { key: key, label: label, status: status, count: found.size }
      Rails.cache.write(cache_key, { sites: found, source_status: source_status }, expires_in: CACHE_TTL) if use_cache
      sites.concat(found)
      sources_checked << source_status
    rescue StandardError => e
      @logger&.warn("[Clients::EnvironmentalHazardClient] #{key} failed for (#{lat}, #{lng}): #{e.class}: #{e.message}")
      sources_checked << {
        key: key,
        label: label,
        status: "error",
        count: 0,
        message: "Registry unavailable or timed out — could not verify."
      }
    end

    def fetch_epa_cimc(lat, lng, radius_km)
      payload = get_json(EPA_CIMC_URL, EPA_CIMC_PATH, arcgis_point_params(lat, lng, radius_km, limit: 40))
      features = extract_geojson_features(payload)

      features.filter_map do |feat|
        coords = extract_point_coords(feat["geometry"])
        next unless coords

        props = stringify_keys(feat["properties"])
        name = present_value(props["PRIMARY_NAME"] || props["SITE_NAME"] || props["NAME"] || props["FACILITY_NAME"]) || "EPA Cleanup Site"
        category, severity = classify_epa_cimc(props)
        city_state = [ present_value(props["CITY_NAME"] || props["CITY"]), present_value(props["STATE_CODE"] || props["STATE"]) ].compact.join(", ").presence
        program = present_value(props["CLEANUP_TYPE"] || props["PROGRAM"] || props["PROG_TYPE"])
        status = present_value(props["NPL_STATUS"] || props["STATUS"] || props["SITE_STATUS"])
        ext_id = present_value(props["REGISTRY_ID"] || props["HANDLER_ID"] || props["EPA_ID"] || props["OBJECTID"] || feat["id"]) || name.parameterize

        build_site(
          id: "epa_cimc:#{ext_id}",
          name: name,
          source: "epa_cimc",
          source_label: "EPA CIMC",
          category: category,
          severity: severity,
          site_lat: coords[0],
          site_lng: coords[1],
          origin_lat: lat,
          origin_lng: lng,
          status: status,
          details: [ program, city_state ].compact.join(" · ").presence,
          external_url: sanitize_http_url(props["URL"] || props["PROFILE_URL"] || props["CIMC_URL"])
        )
      end
    end

    def fetch_usgs_usmin(lat, lng, radius_km)
      payload = get_json(USGS_USMIN_URL, USGS_USMIN_PATH, arcgis_point_params(lat, lng, radius_km, limit: 25))
      features = extract_geojson_features(payload)

      features.filter_map do |feat|
        coords = extract_point_coords(feat["geometry"])
        next unless coords

        props = stringify_keys(feat["properties"])
        name = present_value(props["FTR_NAME"] || props["SITE_NAME"] || props["NAME"] || props["FEATURE_NAME"]) || "Historic Mine Feature"
        ftr_type = present_value(props["FTR_TYPE"] || props["FEATURE_TYPE"] || props["COMMODITY"])
        ext_id = present_value(props["OBJECTID"] || props["FTR_ID"] || feat["id"]) || "#{coords[0].round(4)},#{coords[1].round(4)}"

        build_site(
          id: "usgs_usmin:#{ext_id}",
          name: name,
          source: "usgs_usmin",
          source_label: "USGS USMIN",
          category: "mine_tailings",
          severity: "warning",
          site_lat: coords[0],
          site_lng: coords[1],
          origin_lat: lat,
          origin_lng: lng,
          status: present_value(props["STATUS"] || props["MINE_STATUS"]),
          details: ftr_type ? "Feature: #{ftr_type}" : "Digitized historic mine / tailings feature",
          external_url: sanitize_http_url(props["URL"] || props["REFERENCE"])
        )
      end
    end

    def fetch_uk_ea_landfills(lat, lng, radius_km)
      bbox = compute_bbox(lat, lng, radius_km)
      bbox_str = format("%.5f,%.5f,%.5f,%.5f,CRS:84", bbox[:min_lng], bbox[:min_lat], bbox[:max_lng], bbox[:max_lat])

      payload = get_json(
        UK_EA_LANDFILL_URL,
        UK_EA_LANDFILL_PATH,
        {
          service: "WFS",
          version: "2.0.0",
          request: "GetFeature",
          typeNames: "historic-landfill:Historic_Landfill_Sites",
          srsName: "CRS:84",
          bbox: bbox_str,
          count: 25,
          outputFormat: "application/json"
        }
      )
      features = extract_geojson_features(payload)

      features.filter_map do |feat|
        coords = extract_point_coords(feat["geometry"])
        next unless coords

        props = stringify_keys(feat["properties"]).transform_keys { |k| k.downcase }
        name = present_value(props["site_name"] || props["name"] || props["site_ref"]) || "UK Historic Landfill"
        waste_types = []
        waste_types << "hazardous" if truthy_flag?(props["haz_waste"])
        waste_types << "industrial" if truthy_flag?(props["ind_waste"])
        waste_types << "commercial" if truthy_flag?(props["comm_waste"])
        waste_types << "household" if truthy_flag?(props["house_wast"])
        waste_types << "inert" if truthy_flag?(props["inert_wast"])
        dates = [ present_value(props["first_inpu"]), present_value(props["last_input"]) ].compact.join("–").presence
        ext_id = present_value(props["site_ref"] || props["objectid"] || feat["id"]) || name.parameterize

        detail_parts = []
        detail_parts << "Waste: #{waste_types.join(', ')}" if waste_types.any?
        detail_parts << "Inputs: #{dates}" if dates

        build_site(
          id: "uk_ea_landfill:#{ext_id}",
          name: name,
          source: "uk_ea_landfill",
          source_label: "UK EA Historic Landfill",
          category: "historic_landfill",
          severity: "danger",
          site_lat: coords[0],
          site_lng: coords[1],
          origin_lat: lat,
          origin_lng: lng,
          status: present_value(props["status"]),
          details: detail_parts.join(" · ").presence,
          external_url: sanitize_http_url(props["url"])
        )
      end
    end

    def fetch_osm_hazards(lat, lng, radius_km)
      osm_radius_m = ([ radius_km, 5.0 ].min * 1000.0).round
      coord_clause = format("around:%d,%.5f,%.5f", osm_radius_m, lat, lng)
      query = <<~OVERPASS
        [out:json][timeout:10];
        (
          nwr["landuse"="landfill"](#{coord_clause});
          nwr["landuse"="brownfield"](#{coord_clause});
          nwr["industrial"~"^(smelter|chemical|refinery|scrap_yard|metallurgy|oil_mill|tannery)$",i](#{coord_clause});
          nwr["man_made"~"^(tailings_pond|spoil_heap|wastewater_plant)$",i](#{coord_clause});
          nwr["amenity"="waste_disposal"](#{coord_clause});
          nwr["landuse"="military"](#{coord_clause});
        );
        out center tags 60;
      OVERPASS

      payload = post_form_json(OVERPASS_URL, OVERPASS_PATH, { data: query })
      elements = payload.is_a?(Hash) ? Array(payload["elements"]) : []

      elements.filter_map do |el|
        next unless el.is_a?(Hash)

        osm_type = el["type"].to_s.strip
        osm_id = el["id"].to_s.strip
        next if osm_type.empty? || osm_id.empty?

        s_lat = parse_coord(el["lat"] || el.dig("center", "lat"), -90.0, 90.0)
        s_lng = parse_coord(el["lon"] || el.dig("center", "lon"), -180.0, 180.0)
        next if s_lat.nil? || s_lng.nil?

        tags = el["tags"].is_a?(Hash) ? el["tags"] : {}
        category, severity = classify_osm_tags(tags)
        name = present_value(tags["name:en"] || tags["name"] || tags["operator"]) ||
               "#{CATEGORY_LABELS.fetch(category, 'Industrial / Waste Site')} (OSM ##{osm_id})"
        tag_summary = [ tags["landuse"], tags["industrial"], tags["man_made"], tags["amenity"], tags["substance"] ]
          .filter_map { |v| present_value(v)&.tr("_", " ") }
          .uniq
          .join(", ")

        build_site(
          id: "osm_overpass:#{osm_type}/#{osm_id}",
          name: name,
          source: "osm_overpass",
          source_label: "OpenStreetMap",
          category: category,
          severity: severity,
          site_lat: s_lat,
          site_lng: s_lng,
          origin_lat: lat,
          origin_lng: lng,
          status: nil,
          details: tag_summary.presence,
          external_url: "https://www.openstreetmap.org/#{osm_type}/#{osm_id}"
        )
      end
    end

    def classify_epa_cimc(props)
      haystack = [
        props["SUPERFUND_FLAG"],
        props["NPL_STATUS"],
        props["CLEANUP_TYPE"],
        props["PROGRAM"],
        props["PROG_TYPE"]
      ].compact.join(" ")

      if truthy_flag?(props["SUPERFUND_FLAG"]) || haystack.match?(/superfund|\bnpl\b|\bsems\b/i)
        [ "superfund", "danger" ]
      elsif truthy_flag?(props["RCRA_FLAG"]) || haystack.match?(/\brcra\b|corrective/i)
        [ "rcra_cleanup", "danger" ]
      else
        [ "brownfield", "warning" ]
      end
    end

    def classify_osm_tags(tags)
      landuse = tags["landuse"].to_s.downcase
      man_made = tags["man_made"].to_s.downcase
      industrial = tags["industrial"].to_s.downcase
      amenity = tags["amenity"].to_s.downcase

      if landuse == "landfill" || amenity == "waste_disposal"
        [ "landfill", "danger" ]
      elsif landuse == "brownfield"
        [ "brownfield", "warning" ]
      elsif man_made == "tailings_pond" || man_made == "spoil_heap"
        [ "mine_tailings", "danger" ]
      elsif man_made == "wastewater_plant"
        [ "wastewater", "warning" ]
      elsif landuse == "military"
        [ "military_range", "warning" ]
      elsif industrial.present?
        [ "industrial_smelter", "danger" ]
      else
        [ "brownfield", "warning" ]
      end
    end

    def build_site(id:, name:, source:, source_label:, category:, severity:, site_lat:, site_lng:, origin_lat:, origin_lng:, status:, details:, external_url:)
      dist = haversine_km(origin_lat, origin_lng, site_lat, site_lng)
      {
        id: id,
        name: name,
        source: source,
        source_label: source_label,
        category: category,
        category_label: CATEGORY_LABELS.fetch(category, category.to_s.tr("_", " ").titleize),
        severity: severity,
        latitude: site_lat.round(5),
        longitude: site_lng.round(5),
        distance_km: dist,
        status: status,
        details: details,
        external_url: external_url
      }
    end

    def deduplicate_and_sort(sites)
      seen = {}
      unique = sites.each_with_object([]) do |site, acc|
        key = "#{site[:source]}:#{site[:name].to_s.downcase}:#{site[:latitude].round(3)},#{site[:longitude].round(3)}"
        next if seen[key]

        seen[key] = true
        acc << site
      end
      unique.sort_by { |s| [ s[:distance_km] || Float::INFINITY, s[:severity] == "danger" ? 0 : 1 ] }
    end

    def arcgis_point_params(lat, lng, radius_km, limit:)
      {
        geometry: format("%.5f,%.5f", lng, lat),
        geometryType: "esriGeometryPoint",
        inSR: 4326,
        spatialRel: "esriSpatialRelIntersects",
        distance: (radius_km * 1000.0).round,
        units: "esriSRUnit_Meter",
        outFields: "*",
        returnGeometry: "true",
        outSR: 4326,
        resultRecordCount: limit,
        f: "geojson"
      }
    end

    def build_connection(base_url)
      return @connection if @connection

      Faraday.new(url: base_url) do |f|
        f.options.open_timeout = @open_timeout
        f.options.timeout = @timeout
        f.headers["Accept"] = "application/geo+json, application/json"
        f.headers["User-Agent"] = "DCITailor/1.0 (+https://dci-tailor.glazecalcapp.com)"
        f.adapter Faraday.default_adapter
      end
    end

    def get_json(base_url, path, params)
      resp = build_connection(base_url).get(path, params)
      raise "HTTP #{resp.status}" unless resp.status >= 200 && resp.status < 300

      parse_json_body(resp.body)
    end

    def post_form_json(base_url, path, params)
      resp = build_connection(base_url).post(path) do |req|
        req.headers["Content-Type"] = "application/x-www-form-urlencoded"
        req.body = URI.encode_www_form(params)
      end
      raise "HTTP #{resp.status}" unless resp.status >= 200 && resp.status < 300

      parse_json_body(resp.body)
    end

    def parse_json_body(raw_body)
      body = raw_body.to_s.strip
      return {} if body.empty?
      raise "Unexpected non-JSON response" if body.start_with?("<")

      JSON.parse(body)
    end

    def extract_geojson_features(payload)
      return [] unless payload.is_a?(Hash)

      raise(payload.dig("error", "message") || "ArcGIS error") if payload["error"].is_a?(Hash)

      Array(payload["features"]).select { |f| f.is_a?(Hash) }
    end

    def extract_point_coords(geometry)
      return nil unless geometry.is_a?(Hash)

      type = geometry["type"].to_s
      coords = geometry["coordinates"]
      return nil unless coords.is_a?(Array)

      case type
      when "Point"
        pair_to_lat_lng(coords)
      when "MultiPoint"
        pair_to_lat_lng(coords.first)
      when "Polygon"
        ring_centroid(coords.first)
      when "MultiPolygon"
        ring_centroid(coords.dig(0, 0))
      end
    end

    def pair_to_lat_lng(pair)
      return nil unless pair.is_a?(Array) && pair.size >= 2

      lng = parse_coord(pair[0], -180.0, 180.0)
      lat = parse_coord(pair[1], -90.0, 90.0)
      return nil if lat.nil? || lng.nil?

      [ lat, lng ]
    end

    def ring_centroid(ring)
      return nil unless ring.is_a?(Array) && ring.any?

      pairs = ring.filter_map { |pt| pair_to_lat_lng(pt) }
      return nil if pairs.empty?

      lat = pairs.sum(&:first) / pairs.size.to_f
      lng = pairs.sum(&:last) / pairs.size.to_f
      [ lat, lng ]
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

    def haversine_km(lat1, lng1, lat2, lng2)
      rad = Math::PI / 180.0
      dlat = (lat2 - lat1) * rad
      dlng = (lng2 - lng1) * rad
      a = (Math.sin(dlat / 2.0)**2) +
          (Math.cos(lat1 * rad) * Math.cos(lat2 * rad) * (Math.sin(dlng / 2.0)**2))
      c = 2.0 * Math.atan2(Math.sqrt(a), Math.sqrt([ 1.0 - a, 0.0 ].max))
      (Locations::Directory::EARTH_RADIUS_KM * c).round(2)
    end

    def provider_cache_key(provider, lat, lng, radius_km)
      lat_b = ((lat / 0.005).round * 0.005).round(3)
      lng_b = ((lng / 0.005).round * 0.005).round(3)
      "env_hazard:v1:#{provider}:#{lat_b}:#{lng_b}:#{radius_km.round(1)}"
    end

    def parse_coord(val, min, max)
      return nil if val.nil?

      num = Float(val)
      return nil unless num.finite? && num.between?(min, max)

      num
    rescue ArgumentError, TypeError
      nil
    end

    def parse_radius(raw)
      val = Float(raw)
      val.finite? ? val.clamp(MIN_RADIUS_KM, MAX_RADIUS_KM) : DEFAULT_RADIUS_KM
    rescue ArgumentError, TypeError
      DEFAULT_RADIUS_KM
    end

    def stringify_keys(hash)
      hash.is_a?(Hash) ? hash.transform_keys(&:to_s) : {}
    end

    def present_value(val)
      str = val.to_s.strip
      str.empty? || str.casecmp("null").zero? || str.casecmp("none").zero? ? nil : str
    end

    def truthy_flag?(val)
      %w[y yes true 1 t].include?(val.to_s.strip.downcase)
    end

    def sanitize_http_url(raw)
      str = present_value(raw)
      return nil unless str

      uri = URI.parse(str)
      %w[http https].include?(uri.scheme&.downcase) ? str : nil
    rescue URI::InvalidURIError
      nil
    end
  end
end
