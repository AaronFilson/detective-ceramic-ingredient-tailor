# frozen_string_literal: true

require "faraday"
require "json"
require "rexml/document"

module Clients
  # Queries keyless public environmental hazard, cleanup, historic landfill, and
  # industrial land-use registries around a coordinate concurrently:
  # - US: EPA Cleanups in My Community (CIMC) FeatureServer (Superfund, RCRA, Brownfields, LUST)
  # - US: USGS MRDS WFS 1.0.0 (historic mines, prospects, heavy-metal deposits)
  # - UK (England): Environment Agency Historic Landfills WFS
  # - Global: OpenStreetMap Overpass API with multi-mirror failover
  #
  # Always returns per-registry source status so a timeout or outage is never
  # misrepresented as "0 sites = clean soil". Cache reads/writes stay strictly on
  # the main thread while HTTP fetches execute concurrently in worker threads.
  class EnvironmentalHazardClient
    Result = Struct.new(:lat, :lng, :radius_km, :sites, :sources_checked, keyword_init: true)

    EPA_CIMC_URL = "https://services.arcgis.com"
    EPA_CIMC_PATH = "/cJ9YHowT8TU7DUyn/arcgis/rest/services/Cleanups_in_my_Community_Sites/FeatureServer/0/query"

    USGS_MRDS_URL = "https://mrdata.usgs.gov"
    USGS_MRDS_PATH = "/services/mrds"

    UK_EA_LANDFILL_URL = "https://environment.data.gov.uk"
    UK_EA_LANDFILL_PATH = "/spatialdata/historic-landfill/wfs"

    OVERPASS_MIRRORS = [
      { base_url: "https://overpass-api.de", path: "/api/interpreter" },
      { base_url: "https://overpass.private.coffee", path: "/api/interpreter" },
      { base_url: "https://maps.mail.ru", path: "/osm/tools/overpass/api/interpreter" }
    ].map(&:freeze).freeze

    DEFAULT_RADIUS_KM = 5.0
    MIN_RADIUS_KM = 1.0
    MAX_RADIUS_KM = 15.0
    MAX_SITES = 60
    KM_PER_DEGREE_LAT = 111.32
    DEFAULT_OPEN_TIMEOUT = 4
    DEFAULT_TIMEOUT = 10
    OVERPASS_OPEN_TIMEOUT = 3
    OVERPASS_TIMEOUT = 6
    CACHE_TTL = 12.hours

    TOXIC_MRDS_CODES = /\b(PB|AS|HG|CD|U|TH|ASB|CR|BA|CU|ZN|SB|PYR|S)\b/i

    CATEGORY_LABELS = {
      "superfund" => "EPA Superfund / NPL",
      "rcra_cleanup" => "RCRA Hazardous Waste Cleanup",
      "ust_release" => "Leaking Underground Storage Tank (LUST)",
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
      specs = provider_specs_for(lat_f, lng_f)

      # 1. Read cache on main thread so Solid Cache / ActiveRecord stays off worker threads.
      resolved = {}
      pending = []
      specs.each do |spec|
        if spec[:unsupported]
          resolved[spec[:key]] = {
            sites: [],
            source_status: {
              key: spec[:key],
              label: spec[:label],
              status: "unsupported",
              count: 0,
              message: spec[:message]
            }
          }
          next
        end

        cache_key = provider_cache_key(spec[:key], lat_f, lng_f, radius_f)
        cached = use_cache ? Rails.cache.read(cache_key) : nil
        if cached.is_a?(Hash) && cached[:source_status].is_a?(Hash)
          resolved[spec[:key]] = cached
        else
          pending << spec.merge(cache_key: cache_key)
        end
      end

      # 2. Fan out uncached HTTP requests concurrently.
      threads = pending.map do |spec|
        Thread.new do
          found = send(spec[:fetcher], lat_f, lng_f, radius_f)
          status = found.empty? ? "empty" : "ok"
          source_status = { key: spec[:key], label: spec[:label], status: status, count: found.size }
          if spec[:key] == "osm_overpass"
            effective_km = [ radius_f, 5.0 ].min
            source_status[:effective_radius_km] = effective_km
            if radius_f > 5.0
              source_status[:message] = "Capped to 5 km for Overpass query stability (requested #{radius_f.round(1)} km)."
            end
          end
          {
            key: spec[:key],
            cache_key: spec[:cache_key],
            cacheable: true,
            sites: found,
            source_status: source_status
          }
        rescue StandardError => e
          @logger&.warn("[Clients::EnvironmentalHazardClient] #{spec[:key]} failed for (#{lat_f}, #{lng_f}): #{e.class}: #{e.message}")
          {
            key: spec[:key],
            cache_key: spec[:cache_key],
            cacheable: false,
            sites: [],
            source_status: {
              key: spec[:key],
              label: spec[:label],
              status: "error",
              count: 0,
              message: "Registry unavailable or timed out — could not verify."
            }
          }
        end
      end

      # 3. Join threads and write successful results to cache on main thread.
      threads.each do |thread|
        outcome = thread.value
        entry = { sites: outcome[:sites], source_status: outcome[:source_status] }
        Rails.cache.write(outcome[:cache_key], entry, expires_in: CACHE_TTL) if use_cache && outcome[:cacheable]
        resolved[outcome[:key]] = entry
      end

      sites = []
      sources_checked = []
      specs.each do |spec|
        entry = resolved[spec[:key]]
        next unless entry

        sites.concat(Array(entry[:sites]))
        sources_checked << entry[:source_status]
      end

      Result.new(
        lat: lat_f,
        lng: lng_f,
        radius_km: radius_f,
        sites: deduplicate_and_sort(sites).first(MAX_SITES),
        sources_checked: sources_checked
      )
    end

    private

    def provider_specs_for(lat, lng)
      specs = []
      if Locations::Directory.us_coordinates?(lat, lng)
        specs << { key: "epa_cimc", label: "EPA Cleanups (Superfund / Brownfields / RCRA)", fetcher: :fetch_epa_cimc }
        specs << { key: "usgs_mrds", label: "USGS MRDS Historic Mines & Prospects", fetcher: :fetch_usgs_mrds }
      end
      if Clients::InternationalGeologyClient.england_coordinates?(lat, lng)
        specs << { key: "uk_ea_landfill", label: "UK Environment Agency Historic Landfills", fetcher: :fetch_uk_ea_landfills }
      elsif Clients::InternationalGeologyClient.uk_coordinates?(lat, lng)
        specs << {
          key: "uk_ea_landfill",
          label: "UK Environment Agency Historic Landfills (England only)",
          unsupported: true,
          message: "Not covered — Environment Agency historic landfill registry covers England only (check SEPA / NRW / DAERA)."
        }
      end
      specs << { key: "osm_overpass", label: "OpenStreetMap Landfills & Industrial Sites", fetcher: :fetch_osm_hazards }
      specs
    end

    def fetch_epa_cimc(lat, lng, radius_km)
      payload = get_json(EPA_CIMC_URL, EPA_CIMC_PATH, arcgis_point_params(lat, lng, radius_km, limit: 40))
      features = extract_geojson_features(payload)

      features.filter_map do |feat|
        coords = extract_point_coords(feat["geometry"])
        next unless coords

        props = stringify_keys(feat["properties"])
        name = present_value(
          props["PRIMARY_NAME"] || props["SF_SITE_NAME"] || props["BF_PROPERTY_NAME"] ||
          props["RCRA_HANDLER_NAME"] || props["SITE_NAME"] || props["NAME"]
        ) || "EPA Cleanup Site"
        category, severity = classify_epa_cimc(props)
        status = extract_epa_cimc_status(props)
        details = extract_epa_cimc_details(props)
        ext_id = present_value(
          props["REGISTRY_ID"] || props["SF_SITE_ID"] || props["RCRA_HANDLER_ID"] ||
          props["BF_PROPERTY_ID"] || props["LUST_RELEASE_ID"] || props["OBJECTID"] || feat["id"]
        ) || name.parameterize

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
          details: details,
          external_url: sanitize_http_url(props["URL"] || props["REPOW_REF_URL"] || props["PROFILE_URL"] || props["CIMC_URL"])
        )
      end
    end

    def fetch_usgs_mrds(lat, lng, radius_km)
      bbox = compute_bbox(lat, lng, radius_km)
      params = {
        service: "WFS",
        version: "1.0.0",
        request: "GetFeature",
        typeName: "mrds-high",
        bbox: format("%.5f,%.5f,%.5f,%.5f", bbox[:min_lng], bbox[:min_lat], bbox[:max_lng], bbox[:max_lat]),
        maxFeatures: 25
      }

      resp = build_connection(USGS_MRDS_URL, accept: "application/xml, text/xml, application/json").get(USGS_MRDS_PATH, params)
      raise "HTTP #{resp.status}" unless resp.status >= 200 && resp.status < 300

      body = resp.body.to_s.strip
      return [] if body.empty?

      if body.start_with?("{", "[")
        parse_mrds_geojson(JSON.parse(body), lat, lng)
      else
        parse_mrds_xml(body, lat, lng)
      end
    end

    def parse_mrds_xml(xml_body, origin_lat, origin_lng)
      doc = REXML::Document.new(xml_body)
      features = []

      doc.elements.each("//*[local-name()='mrds-high']") do |el|
        coord_text = el.elements[".//*[local-name()='Point']/*[local-name()='coordinates']"]&.text ||
                     el.elements[".//*[local-name()='coordinates']"]&.text
        next unless coord_text

        first_pair = coord_text.strip.split(/\s+/).first
        lng_str, lat_str = first_pair.to_s.split(",")
        s_lat = parse_coord(lat_str, -90.0, 90.0)
        s_lng = parse_coord(lng_str, -180.0, 180.0)
        next if s_lat.nil? || s_lng.nil?

        dep_id = xml_child_text(el, "dep_id")
        name = xml_child_text(el, "site_name") || "Historic Mine (MRDS ##{dep_id || 'Unknown'})"
        dev_stat = xml_child_text(el, "dev_stat")
        code_list = xml_child_text(el, "code_list")
        raw_url = xml_child_text(el, "url")
        fallback_url = dep_id ? "https://mrdata.usgs.gov/mrds/show-mrds.php?dep_id=#{dep_id}" : nil

        features << build_mrds_site(
          dep_id: dep_id || "#{s_lat.round(4)},#{s_lng.round(4)}",
          name: name,
          dev_stat: dev_stat,
          code_list: code_list,
          url: raw_url || fallback_url,
          site_lat: s_lat,
          site_lng: s_lng,
          origin_lat: origin_lat,
          origin_lng: origin_lng
        )
      end

      features
    end

    def parse_mrds_geojson(payload, origin_lat, origin_lng)
      extract_geojson_features(payload).filter_map do |feat|
        coords = extract_point_coords(feat["geometry"])
        next unless coords

        props = stringify_keys(feat["properties"]).transform_keys(&:downcase)
        dep_id = present_value(props["dep_id"] || feat["id"])
        name = present_value(props["site_name"] || props["name"]) || "Historic Mine"
        code_list = present_value(props["code_list"] || [ props["commod1"], props["commod2"] ].compact.join(" "))
        fallback_url = dep_id ? "https://mrdata.usgs.gov/mrds/show-mrds.php?dep_id=#{dep_id}" : nil

        build_mrds_site(
          dep_id: dep_id || "#{coords[0].round(4)},#{coords[1].round(4)}",
          name: name,
          dev_stat: present_value(props["dev_stat"]),
          code_list: code_list,
          url: props["url"] || fallback_url,
          site_lat: coords[0],
          site_lng: coords[1],
          origin_lat: origin_lat,
          origin_lng: origin_lng
        )
      end
    end

    def build_mrds_site(dep_id:, name:, dev_stat:, code_list:, url:, site_lat:, site_lng:, origin_lat:, origin_lng:)
      toxic_match = code_list.to_s.match?(TOXIC_MRDS_CODES)
      commodity_names = decode_mrds_codes(code_list)
      details = commodity_names.any? ? "Commodities: #{commodity_names.join(', ')}" : "Documented mineral deposit / historic mine"

      build_site(
        id: "usgs_mrds:#{dep_id}",
        name: name,
        source: "usgs_mrds",
        source_label: "USGS MRDS",
        category: "mine_tailings",
        severity: toxic_match ? "danger" : "warning",
        site_lat: site_lat,
        site_lng: site_lng,
        origin_lat: origin_lat,
        origin_lng: origin_lng,
        status: dev_stat,
        details: details,
        external_url: sanitize_http_url(url)
      )
    end

    def decode_mrds_codes(code_list)
      return [] if code_list.blank?

      code_list.to_s.split(/[\s,;\/]+/).filter_map do |token|
        code = token.strip.upcase
        next if code.empty?

        Clients::UsgsMrdsClient::MRDS_CODE_MAP[code] || (code == "ASB" ? "Asbestos" : code)
      end.uniq.first(6)
    end

    def xml_child_text(element, local_name)
      present_value(element.elements["*[local-name()='#{local_name}']"]&.text)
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

        props = stringify_keys(feat["properties"]).transform_keys(&:downcase)
        name = present_value(props["site_name"] || props["name"] || props["hld_ref"] || props["site_ref"]) || "UK Historic Landfill"
        waste_types = []
        waste_types << "special/hazardous" if truthy_flag?(props["special"]) || truthy_flag?(props["haz_waste"])
        waste_types << "liquid sludge" if truthy_flag?(props["liquidslud"])
        waste_types << "industrial" if truthy_flag?(props["industrial"]) || truthy_flag?(props["ind_waste"])
        waste_types << "commercial" if truthy_flag?(props["commercial"]) || truthy_flag?(props["comm_waste"])
        waste_types << "household" if truthy_flag?(props["household"]) || truthy_flag?(props["house_wast"])
        waste_types << "inert" if truthy_flag?(props["inert"]) || truthy_flag?(props["inert_wast"])

        first_in = clean_iso_date(props["firstinput"] || props["first_inpu"])
        last_in = clean_iso_date(props["lastinput"] || props["last_input"])
        dates = [ first_in, last_in ].compact.uniq.join("–").presence
        address = present_value(props["site_add"] || props["ea_area"])
        ext_id = present_value(props["hld_ref"] || props["site_ref"] || props["objectid"] || feat["id"]) || name.parameterize

        detail_parts = []
        detail_parts << "Waste: #{waste_types.join(', ')}" if waste_types.any?
        detail_parts << "Inputs: #{dates}" if dates
        detail_parts << address if address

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
          status: present_value(props["status"]) || (truthy_flag?(props["licenced"]) ? "Historic licensed tip" : nil),
          details: detail_parts.join(" · ").presence,
          external_url: sanitize_http_url(props["url"])
        )
      end
    end

    def fetch_osm_hazards(lat, lng, radius_km)
      bbox = compute_bbox(lat, lng, [ radius_km, 5.0 ].min)
      bbox_clause = format("%.5f,%.5f,%.5f,%.5f", bbox[:min_lat], bbox[:min_lng], bbox[:max_lat], bbox[:max_lng])
      query = <<~OVERPASS
        [out:json][timeout:6][bbox:#{bbox_clause}];
        (
          nwr["landuse"="landfill"];
          nwr["landuse"="brownfield"];
          nwr["landuse"="military"];
          nwr["man_made"="tailings_pond"];
          nwr["man_made"="spoil_heap"];
          nwr["man_made"="wastewater_plant"];
          nwr["amenity"="waste_disposal"];
          nwr["industrial"~"^(smelter|chemical|refinery|scrap_yard|metallurgy)$",i];
        );
        out center tags 60;
      OVERPASS

      payload = post_overpass_with_failover(query)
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

    def post_overpass_with_failover(query)
      last_error = nil
      OVERPASS_MIRRORS.each do |mirror|
        begin
          conn = build_connection(
            mirror[:base_url],
            open_timeout: OVERPASS_OPEN_TIMEOUT,
            timeout: OVERPASS_TIMEOUT,
            accept: "application/json"
          )
          resp = conn.post(mirror[:path]) do |req|
            req.headers["Content-Type"] = "application/x-www-form-urlencoded"
            req.body = URI.encode_www_form(data: query)
          end
          if resp.status >= 200 && resp.status < 300
            return parse_json_body(resp.body)
          end

          last_error = RuntimeError.new("Overpass #{mirror[:base_url]} HTTP #{resp.status}")
        rescue StandardError => e
          last_error = e
        end
      end

      raise(last_error || "All Overpass mirrors unavailable")
    end

    def classify_epa_cimc(props)
      symbol = props["MAP_SYMBOL_CODE"].to_s.upcase.strip
      haystack = [
        props["SUPERFUND_FLAG"],
        props["NPL_STATUS"],
        props["CLEANUP_TYPE"],
        props["PROGRAM"],
        props["PROG_TYPE"]
      ].compact.join(" ")

      if present_value(props["SF_SITE_ID"]) ||
         present_value(props["SF_NPL_CODE"]) ||
         present_value(props["SF_NON_NPL_CODE"]) ||
         present_value(props["EPAOSC_SITE_ID"]) ||
         symbol == "INS" ||
         symbol.include?("S") ||
         truthy_flag?(props["SUPERFUND_FLAG"]) ||
         haystack.match?(/superfund|\bnpl\b|\bsems\b/i)
        [ "superfund", "danger" ]
      elsif present_value(props["RCRA_HANDLER_ID"]) ||
            symbol.include?("R") ||
            truthy_flag?(props["RCRA_FLAG"]) ||
            haystack.match?(/\brcra\b|corrective/i)
        [ "rcra_cleanup", "danger" ]
      elsif present_value(props["LUST_RELEASE_ID"]) || present_value(props["LUST_ID"])
        [ "ust_release", "warning" ]
      else
        [ "brownfield", "warning" ]
      end
    end

    def extract_epa_cimc_status(props)
      direct = present_value(
        props["FD_NPL_STATUS_NAME"] || props["SF_NON_NPL_STATUS"] || props["EPAOSC_STATUS"] ||
        props["UST_STATUS"] || props["NPL_STATUS"] || props["STATUS"] || props["SITE_STATUS"]
      )
      return direct if direct

      reuse = present_value(props["BF_READY_FOR_REUSE_IND"] || props["SF_READY_FOR_REUSE_IND"])
      return "Ready for reuse" if reuse&.casecmp("Y")&.zero?
      return "Assessment / cleanup" if reuse&.casecmp("N")&.zero?

      nil
    end

    def extract_epa_cimc_details(props)
      parts = []
      parts << present_value(props["CLEANUP_TYPE"] || props["PROGRAM"] || props["PROG_TYPE"])
      parts << present_value(props["LOCATION_ADDRESS"])
      city_state = [ present_value(props["CITY_NAME"] || props["CITY"]), present_value(props["STATE_CODE"] || props["STATE"]) ].compact.join(", ").presence
      parts << city_state
      watershed = present_value(props["CAT_NAME"])
      parts << "Watershed: #{watershed}" if watershed
      substance = present_value(props["UST_SUBSTANCE"])
      parts << "Substance: #{substance}" if substance
      parts.compact.uniq.join(" · ").presence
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

    def build_connection(base_url, open_timeout: @open_timeout, timeout: @timeout, accept: "application/geo+json, application/json")
      return @connection if @connection

      Faraday.new(url: base_url) do |f|
        f.options.open_timeout = open_timeout
        f.options.timeout = timeout
        f.headers["Accept"] = accept
        f.headers["User-Agent"] = "DCITailor/1.0 (+https://dci-tailor.glazecalcapp.com)"
        f.adapter Faraday.default_adapter
      end
    end

    def get_json(base_url, path, params)
      resp = build_connection(base_url).get(path, params)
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
      "env_hazard:v2:#{provider}:#{lat_b}:#{lng_b}:#{radius_km.round(1)}"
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

    def clean_iso_date(raw)
      str = present_value(raw)
      return nil unless str

      str.sub(/[T ].*\z/, "").sub(/Z\z/i, "")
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
