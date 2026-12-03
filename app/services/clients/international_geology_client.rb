# frozen_string_literal: true

require "faraday"
require "json"
require "rgeo/geo_json"
require "zlib"

module Clients
  # Queries keyless national and pan-European geological survey OGC APIs / WFS / WMS
  # services when Macrostrat returns nil or coarse continental (<1:1M) polygons:
  # - UK & Northern Ireland: British Geological Survey (BGS) OGC API Features (1:625k)
  # - Nordics: Sweden SGU OGC API, Finland GTK WFS, Norway NGU WFS, Denmark GEUS / EGDI WFS
  # - Benelux: Netherlands PDOK BRO 1:50k WMS + Flanders DOV / EGDI WFS
  # - Continental Europe (DACH, Ireland, France, Iberia, Italy): EuroGeoSurveys EGDI WFS
  # - Japan: Geological Survey of Japan (GSJ / AIST) Seamless 1:200k English WMS
  # - South Korea: KIGAM GeoBigData WMS (when `KIGAM_API_KEY` is configured)
  # - Australia: Geoscience Australia Surface Geology WFS / REST
  # - New Zealand: GNS Science QMAP 1:250k WFS
  class InternationalGeologyClient
    class Error < StandardError; end

    NAMESPACED_ID_BASE = 1_500_000_000
    NAMESPACED_ID_MOD = 500_000_000
    DEFAULT_OPEN_TIMEOUT = 4
    DEFAULT_TIMEOUT = 8

    MULTILINGUAL_LITHOLOGY_GLOSSARY = [
      [ /\b(?:pegmatit\w*|pegmatiitti)\b/i, "pegmatite" ],
      [ /\b(?:granit\w*|graniitti|rapakivi)\b/i, "granite" ],
      [ /\b(?:granodiorit\w*|granodioriitti)\b/i, "granodiorite" ],
      [ /\b(?:anorthosit\w*|anortosit\w*|anortosiitti)\b/i, "anorthosite" ],
      [ /\b(?:syenit\w*|syeniitti|larvikit\w*)\b/i, "syenite" ],
      [ /\b(?:basalt\w*|basaltti|diabas\w*)\b/i, "basalt" ],
      [ /\b(?:rhyolit\w*|ryolit\w*|ryoliitti|porfyr\w*)\b/i, "rhyolite" ],
      [ /\b(?:gnejs\w*|gneis\w*|gneissi)\b/i, "gneiss" ],
      [ /\b(?:glimmerskiffer|skiffer|leirstein|savikivi|liuske)\b/i, "shale, schist" ],
      [ /\b(?:kalksten\w*|kalkstein\w*|kalkkikivi|kalksteen|krijt)\b/i, "limestone" ],
      [ /\b(?:dolomit\w*|dolomiitti)\b/i, "dolomite" ],
      [ /\b(?:kvartsit\w*|kvartsiitti|sandsten\w*|sandstein\w*)\b/i, "sandstone, quartzite" ],
      [ /\b(?:morän\w*|moreeni|boulder\s+clay)\b/i, "glacial till" ],
      [ /\b(?:älvsediment\w*|svämsediment\w*|ooivaag\w*|poldervaag\w*|rivierklei)\b/i, "alluvial clay" ],
      [ /\b(?:glaciallera|ishavslera|postglaciallera|zeeklei)\b/i, "marine clay" ],
      [ /\b(?:lera|leire|ler|savi|klei|zavel|leem)\b/i, "clay" ],
      [ /\b(?:veen\w*|torv|turve)\b/i, "peat" ],
      [ /\b(?:podzol\w*|dekzand|duinzand)\b/i, "sand" ]
    ].freeze

    def self.south_korea_coordinates?(lat, lng)
      la = lat.to_f
      ln = lng.to_f
      (la.between?(33.1, 34.0) && ln.between?(126.0, 127.0)) ||
        (la.between?(37.3, 38.1) && ln.between?(124.5, 131.0) && (ln <= 129.6 || ln >= 130.7)) ||
        (la.between?(34.0, 38.65) && ln.between?(125.5, 129.6) && !(la < 34.8 && ln > 129.1))
    end

    def self.japan_coordinates?(lat, lng)
      la = lat.to_f
      ln = lng.to_f
      return false if south_korea_coordinates?(la, ln)

      (la.between?(24.0, 30.2) && ln.between?(122.9, 131.6)) ||
        (la.between?(30.2, 35.8) && ln.between?(128.6, 141.5)) ||
        (la.between?(35.8, 41.6) && ln.between?(135.0, 142.5)) ||
        (la.between?(41.4, 45.65) && ln.between?(139.3, 145.9))
    end

    def self.uk_coordinates?(lat, lng)
      la = lat.to_f
      ln = lng.to_f
      # Great Britain + Outer Hebrides + Northern Ireland (excludes Republic of Ireland & Normandy)
      gb_mainland = la.between?(49.9, 60.9) && ln.between?(-5.75, 1.8) && !(la < 51.05 && ln > 0.2)
      scottish_isles = la.between?(55.4, 60.9) && ln.between?(-7.7, -5.75)
      northern_ireland = la.between?(54.02, 55.35) && ln.between?(-8.18, -5.42)
      gb_mainland || scottish_isles || northern_ireland
    end

    def self.england_coordinates?(lat, lng)
      return false unless uk_coordinates?(lat, lng)

      la = lat.to_f
      ln = lng.to_f
      # Exclude Northern Ireland
      return false if ln < -5.42 && la >= 54.0
      # Exclude Scotland (north of Berwick/Solway border)
      return false if la > 55.81 || (la > 55.0 && ln < -2.2) || (la > 54.85 && ln < -3.05)
      # Exclude Wales (west of approx. Chepstow–Chester corridor)
      return false if la.between?(51.35, 53.45) && ln < -2.75

      true
    end

    def self.benelux_coordinates?(lat, lng)
      la = lat.to_f
      ln = lng.to_f
      (la.between?(50.75, 53.65) && ln.between?(3.35, 7.22)) ||
        (la.between?(49.50, 51.51) && ln.between?(2.54, 6.40))
    end

    def self.nordic_coordinates?(lat, lng)
      la = lat.to_f
      ln = lng.to_f
      (la.between?(54.55, 57.80) && ln.between?(8.05, 15.30)) ||
        (la.between?(55.30, 71.25) && ln.between?(4.50, 31.60) && !(la < 59.7 && ln > 19.2))
    end

    def self.region_for(lat, lng)
      return nil unless lat.is_a?(Numeric) && lng.is_a?(Numeric)

      la = lat.to_f
      ln = lng.to_f
      return nil unless la.finite? && ln.finite?

      return :kigam_korea if south_korea_coordinates?(la, ln)
      return :gsj_japan if japan_coordinates?(la, ln)
      return :bgs_uk if uk_coordinates?(la, ln)
      return :benelux_pdok if benelux_coordinates?(la, ln)
      return :nordics_fennoscandia if nordic_coordinates?(la, ln)
      return :europe_egdi if la.between?(34.5, 71.5) && ln.between?(-10.8, 31.6)
      return :ga_australia if la.between?(-44.5, -10.0) && ln.between?(112.0, 154.0)
      return :gns_nz if la.between?(-47.5, -34.0) && ln.between?(166.0, 179.0)

      nil
    end

    def self.supported_coordinates?(lat, lng)
      !region_for(lat, lng).nil?
    end

    def self.lookup(lat:, lng:, material_category: nil, **options)
      new(**options).lookup(lat: lat, lng: lng, material_category: material_category)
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

    def lookup(lat:, lng:, material_category: nil)
      lat_f = Float(lat)
      lng_f = Float(lng)
      region = self.class.region_for(lat_f, lng_f)
      return nil unless region

      candidate = case region
      when :bgs_uk
        lookup_bgs_uk(lat_f, lng_f, material_category) ||
          lookup_egdi_surface_geology(lat_f, lng_f, provider_label: "EGDI UK / Ireland", material_category: material_category)
      when :benelux_pdok
        lookup_benelux(lat_f, lng_f, material_category)
      when :nordics_fennoscandia
        lookup_nordics(lat_f, lng_f, material_category)
      when :europe_egdi
        lookup_egdi_surface_geology(lat_f, lng_f, provider_label: "EGDI Europe", material_category: material_category)
      when :kigam_korea
        lookup_kigam_korea(lat_f, lng_f)
      when :gsj_japan
        lookup_gsj_japan(lat_f, lng_f)
      when :ga_australia
        lookup_ga_australia(lat_f, lng_f)
      when :gns_nz
        lookup_gns_nz(lat_f, lng_f)
      end
      return nil unless candidate

      upsert_geologic_unit(candidate)
    rescue StandardError => e
      @logger&.warn("[Clients::InternationalGeologyClient] lookup failed for (#{lat}, #{lng}): #{e.class}: #{e.message}")
      nil
    end

    private

    def geo_factory
      @geo_factory ||= RGeo::Cartesian.preferred_factory(srid: 4326)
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
      return nil unless resp.status >= 200 && resp.status < 300

      body = resp.body.to_s.strip
      return nil if body.empty? || body.start_with?("<")

      JSON.parse(body)
    rescue JSON::ParserError
      nil
    end

    def lookup_bgs_uk(lat, lng, material_category)
      collections = if material_category.to_s == "wild_clay"
        %w[bgsgeology625ksuperficial bgsgeology625kbedrock]
      else
        %w[bgsgeology625kbedrock bgsgeology625ksuperficial]
      end

      delta = 0.004
      bbox_str = format("%.5f,%.5f,%.5f,%.5f", lng - delta, lat - delta, lng + delta, lat + delta)

      collections.each do |collection|
        payload = get_json(
          "https://ogcapi.bgs.ac.uk",
          "/collections/#{collection}/items",
          { bbox: bbox_str, limit: 5, f: "json" }
        )
        feat, boundary = select_covering_feature_with_boundary(payload, lat, lng)
        next unless feat

        props = feat["properties"].is_a?(Hash) ? feat["properties"] : {}
        name = present(props["lex_d"] || props["lex_rcs_d"] || props["name"] || props["lex"])
        next unless name

        lith = enrich_multilingual_lithology(present(props["rcs_d"] || props["lithology"] || props["rcs_x"]) || name)
        age = [ present(props["max_period"]), present(props["min_period"]) ].compact.uniq.join(" - ").presence ||
              present(props["age"] || props["era"])
        lex_code = present(props["lex"] || props["lex_rcs_i"]) || name
        poly_key = polygon_identity_key(feat, props, lex_code, boundary, lat, lng)
        url = present(props["bgsref"] || props["uri"]) || "https://webapps.bgs.ac.uk/lexicon/lexicon.cfm?pub=#{ERB::Util.url_encode(lex_code.to_s.split('-').first.to_s)}"

        return {
          macrostrat_id: namespaced_unit_id("bgs_uk", "#{collection}:#{poly_key}"),
          name: name,
          strat_name: present(props["lex_d"] || props["rank"]),
          age: age || (collection.include?("superficial") ? "Quaternary" : nil),
          map_scale: "small",
          boundary: boundary,
          lithology: {
            "raw" => lith,
            "descrip" => present(props["lex_rcs_d"]),
            "provider_code" => "bgs_uk",
            "provider_label" => "BGS 625k",
            "ref_source" => "British Geological Survey GeoIndex / BGS Geology 625k (OGL)",
            "url" => url
          }.compact
        }
      end

      nil
    end

    def lookup_gsj_japan(lat, lng)
      # Primary: GSJ (AIST) Seamless Digital Geological Map v2 official REST point API
      payload = get_json(
        "https://gbank.gsj.jp",
        "/seamless/v2/api/1.3.1/legend.json",
        { point: format("%.5f,%.5f", lat, lng) }
      )

      feat = nil
      boundary = nil
      props = nil

      if payload.is_a?(Hash) && (payload.key?("symbol") || payload.key?("group_en") || payload.key?("lithology_en"))
        feat = payload
        props = payload
      else
        delta = 0.01
        bbox_str = format("%.5f,%.5f,%.5f,%.5f", lat - delta, lng - delta, lat + delta, lng + delta)
        wms_payload = get_json(
          "https://ows.gsj.jp",
          "/ows/seamlessgeology200k_d_en",
          {
            SERVICE: "WMS",
            VERSION: "1.3.0",
            REQUEST: "GetFeatureInfo",
            LAYERS: "area",
            QUERY_LAYERS: "area",
            STYLES: "",
            CRS: "EPSG:4326",
            BBOX: bbox_str,
            WIDTH: 101,
            HEIGHT: 101,
            I: 50,
            J: 50,
            INFO_FORMAT: "application/geo+json"
          }
        )
        feat, boundary = select_covering_feature_with_boundary(wms_payload, lat, lng)
        return nil unless feat

        props = feat["properties"].is_a?(Hash) ? feat["properties"] : feat
      end

      lith = present(props["lithology_en"] || props["lithology"] || props["rock_en"])
      group = present(props["group_en"] || props["formation_en"] || props["name_en"] || props["title"])
      age = present(props["formationAge_en"] || props["age_en"] || props["era_en"])
      symbol = present(props["symbol"] || props["ID"] || feat["id"])
      name = group || lith
      return nil unless name

      poly_key = polygon_identity_key(feat, props, symbol || "#{name}:#{age}", boundary, lat, lng)
      {
        macrostrat_id: namespaced_unit_id("gsj_japan", poly_key),
        name: name,
        strat_name: group || symbol,
        age: age,
        map_scale: "medium",
        boundary: boundary,
        lithology: {
          "raw" => enrich_multilingual_lithology(lith || name),
          "descrip" => [ age, group, lith ].compact.join(" — "),
          "provider_code" => "gsj_japan",
          "provider_label" => "GSJ Seamless 200k",
          "ref_source" => "Geological Survey of Japan (AIST) Seamless Digital Geological Map 1:200,000",
          "url" => "https://gbank.gsj.jp/seamless/v2/viewer/?lang=en&center=#{lat.round(4)},#{lng.round(4)}&z=12"
        }.compact
      }
    end

    def lookup_ga_australia(lat, lng)
      delta = 0.008
      bbox_str = format("%.5f,%.5f,%.5f,%.5f,CRS:84", lng - delta, lat - delta, lng + delta, lat + delta)
      payload = get_json(
        "https://services.ga.gov.au",
        "/gis/rest/services/GA_Surface_Geology/MapServer/10/query",
        {
          geometry: format("%.5f,%.5f", lng, lat),
          geometryType: "esriGeometryPoint",
          inSR: 4326,
          spatialRel: "esriSpatialRelIntersects",
          outFields: "*",
          returnGeometry: "true",
          outSR: 4326,
          f: "geojson"
        }
      ) || get_json(
        "https://services.ga.gov.au",
        "/gis/services/Surface_Geology_of_Australia/MapServer/WFSServer",
        {
          service: "WFS",
          version: "2.0.0",
          request: "GetFeature",
          typeNames: "Surface_Geology_of_Australia:GeologicUnitPolygons1M",
          srsName: "CRS:84",
          bbox: bbox_str,
          count: 5,
          outputFormat: "GEOJSON"
        }
      )
      feat, boundary = select_covering_feature_with_boundary(payload, lat, lng)
      return nil unless feat

      props = (feat["properties"].is_a?(Hash) ? feat["properties"] : {}).transform_keys { |k| k.to_s.downcase }
      name = present(props["name"] || props["unitname"] || props["mapsymbol"])
      return nil unless name

      lith = present(props["lithology"] || props["descr"] || props["description"])
      age = present(props["geolhist"] || props["age"] || props["rep_age"])
      strat_no = present(props["stratno"] || props["eno"]) || name
      poly_key = polygon_identity_key(feat, props, strat_no, boundary, lat, lng)

      {
        macrostrat_id: namespaced_unit_id("ga_australia", poly_key),
        name: name,
        strat_name: present(props["stratname"] || name),
        age: age,
        map_scale: "small",
        boundary: boundary,
        lithology: {
          "raw" => enrich_multilingual_lithology(lith || name),
          "descrip" => present(props["descr"] || props["description"]),
          "provider_code" => "ga_australia",
          "provider_label" => "Geoscience Australia",
          "ref_source" => "Geoscience Australia Surface Geology of Australia (CC-BY 4.0)",
          "url" => "https://portal.ga.gov.au/"
        }.compact
      }
    end

    def lookup_gns_nz(lat, lng)
      delta = 0.006
      bbox_str = format("%.5f,%.5f,%.5f,%.5f,EPSG:4326", lng - delta, lat - delta, lng + delta, lat + delta)
      payload = get_json(
        "https://maps.gns.cri.nz",
        "/geology/wfs",
        {
          service: "WFS",
          version: "1.0.0",
          request: "GetFeature",
          typeName: "gns:NZL_GNS_250K_geological_units",
          srsName: "EPSG:4326",
          bbox: bbox_str,
          maxFeatures: 5,
          outputFormat: "application/json"
        }
      )
      feat, boundary = select_covering_feature_with_boundary(payload, lat, lng)
      return nil unless feat

      props = (feat["properties"].is_a?(Hash) ? feat["properties"] : {}).transform_keys { |k| k.to_s.downcase }
      name = present(props["stratigraphic_unit_name"] || props["unit_name"] || props["text_code"] || props["map_symbol"])
      return nil unless name

      lith = present(props["main_rock"] || props["rock_class"] || props["rock_group"] || props["description"])
      age = present(props["geological_age"] || props["age"])
      unit_id = present(props["identifier"] || props["text_code"]) || name
      poly_key = polygon_identity_key(feat, props, unit_id, boundary, lat, lng)

      {
        macrostrat_id: namespaced_unit_id("gns_nz", poly_key),
        name: name,
        strat_name: present(props["stratigraphic_group_name"] || name),
        age: age,
        map_scale: "medium",
        boundary: boundary,
        lithology: {
          "raw" => enrich_multilingual_lithology(lith || name),
          "descrip" => present(props["description"]),
          "provider_code" => "gns_nz",
          "provider_label" => "GNS QMAP 250k",
          "ref_source" => "GNS Science QMAP 1:250,000 Geological Map of New Zealand (CC-BY 4.0)",
          "url" => present(props["uri"]) || "https://data.gns.cri.nz/geology/"
        }.compact
      }
    end

    def lookup_nordics(lat, lng, material_category)
      # 1. Finland GTK (east of Gulf of Bothnia / Torne River, excluding northern Norwegian Finnmark > 68.6°N)
      if (lat.between?(59.7, 65.8) && lng.between?(19.25, 31.6)) ||
          (lat.between?(65.8, 68.6) && lng.between?(23.9, 30.6)) ||
          (lat.between?(68.6, 70.09) && lng.between?(25.6, 29.3) && !(lat > 69.9 && lng > 27.0))
        gtk = lookup_gtk_finland(lat, lng)
        return gtk if gtk
      end

      # 2. Norway NGU (west of Swedish border along Scandes / Svinesund)
      if (lat.between?(57.95, 59.95) && lng.between?(4.5, 11.45)) ||
          (lat.between?(59.95, 64.5) && lng.between?(4.5, 12.3)) ||
          (lat.between?(64.5, 68.5) && lng.between?(10.0, 16.5)) ||
          (lat.between?(68.5, 71.25) && lng.between?(15.0, 31.2))
        ngu = lookup_ngu_norway(lat, lng)
        return ngu if ngu
      end

      # 3. Sweden SGU OGC API - Features (excludes Danish Zealand < 56.1°N & < 12.65°E, and Bornholm)
      is_bornholm = lat.between?(54.95, 55.35) && lng.between?(14.65, 15.20)
      is_zealand = lat < 56.10 && lng < 12.65
      if !is_bornholm && !is_zealand &&
          ((lat.between?(55.3, 65.8) && lng.between?(11.1, 19.6)) ||
           (lat.between?(65.8, 69.06) && lng.between?(14.5, 24.18)))
        sgu = lookup_sgu_sweden(lat, lng, material_category)
        return sgu if sgu
      end

      # 4. Denmark GEUS & Pan-Nordic EGDI WFS fallback (Bornholm, Jutland, Zealand, Fennoscandia)
      lookup_egdi_surface_geology(lat, lng, provider_label: "GEUS / EGDI Nordics", material_category: material_category)
    end

    def lookup_sgu_sweden(lat, lng, material_category)
      service_and_collection = if material_category.to_s == "wild_clay"
        [
          [ "jordarter25k-100k", "grundlager" ],
          [ "jordarter1miljon", "grundlager" ]
        ]
      else
        [
          [ "berggrund50k-250k", "geologisk-enhet-yta" ],
          [ "berggrund1miljon", "geologisk-enhet-yta" ]
        ]
      end

      delta = 0.005
      bbox_str = format("%.5f,%.5f,%.5f,%.5f", lng - delta, lat - delta, lng + delta, lat + delta)

      service_and_collection.each do |service, collection|
        payload = get_json(
          "https://api.sgu.se",
          "/oppnadata/#{service}/ogc/features/v1/collections/#{collection}/items",
          { bbox: bbox_str, limit: 5, f: "json" }
        )
        feat, boundary = select_covering_feature_with_boundary(payload, lat, lng)
        next unless feat

        props = (feat["properties"].is_a?(Hash) ? feat["properties"] : {}).transform_keys { |k| k.to_s.downcase }
        name = present(props["bergart_tx"] || props["jordart_tx"] || props["geologisk_enhet_tx"] || props["litologi"] || props["namn"] || props["name"])
        next unless name

        lith = enrich_multilingual_lithology(present(props["litologi"] || props["bergart_tx"] || props["jordart_tx"] || props["beskrivning"]) || name)
        age = present(props["alder_tx"] || props["geologisk_alder"] || (service.start_with?("jordarter") ? "Quaternary" : nil))
        unit_id = present(props["objektidentitet"] || props["id"]) || name
        poly_key = polygon_identity_key(feat, props, unit_id, boundary, lat, lng)
        scale = service.include?("25k") ? "large" : (service.include?("1miljon") ? "small" : "medium")

        return {
          macrostrat_id: namespaced_unit_id("sgu_sweden", "#{service}:#{poly_key}"),
          name: name,
          strat_name: present(props["tektonisk_enhet_tx"] || props["lithostrat"] || name),
          age: age,
          map_scale: scale,
          boundary: boundary,
          lithology: {
            "raw" => lith,
            "descrip" => present(props["beskrivning"]),
            "provider_code" => "sgu_sweden",
            "provider_label" => "SGU Sweden",
            "ref_source" => "Geological Survey of Sweden (SGU) Öppna Data OGC API (CC-BY 4.0)",
            "url" => "https://apps.sgu.se/kartvisare/"
          }.compact
        }
      end
      nil
    end

    def lookup_gtk_finland(lat, lng)
      delta = 0.008
      bbox_str = format("%.5f,%.5f,%.5f,%.5f,CRS:84", lng - delta, lat - delta, lng + delta, lat + delta)
      payload = get_json(
        "https://gtkdata.gtk.fi",
        "/arcgis/rest/services/GTKTietotuotteet/SuomenKallioperakartta200k/MapServer/4/query",
        {
          geometry: format("%.5f,%.5f", lng, lat),
          geometryType: "esriGeometryPoint",
          inSR: 4326,
          spatialRel: "esriSpatialRelIntersects",
          outFields: "*",
          returnGeometry: "true",
          outSR: 4326,
          f: "geojson"
        }
      ) || get_json(
        "https://gtkdata.gtk.fi",
        "/arcgis/services/GTKTietotuotteet/SuomenKallioperakartta200k/MapServer/WFSServer",
        {
          service: "WFS",
          version: "2.0.0",
          request: "GetFeature",
          typeNames: "SuomenKallioperakartta200k:Kallioperakartta200k",
          srsName: "CRS:84",
          bbox: bbox_str,
          count: 5,
          outputFormat: "GEOJSON"
        }
      )
      feat, boundary = select_covering_feature_with_boundary(payload, lat, lng)
      return nil unless feat

      props = (feat["properties"].is_a?(Hash) ? feat["properties"] : {}).transform_keys { |k| k.to_s.downcase }
      name = present(props["rock_name_en"] || props["kivilaji"] || props["lithology_en"] || props["strat_unit"] || props["name"])
      return nil unless name

      lith = enrich_multilingual_lithology(present(props["lithology_en"] || props["rock_name_en"] || props["kivilaji"]) || name)
      age = present(props["age_en"] || props["ika"] || props["era"])
      unit_id = present(props["objectid"] || feat["id"]) || name
      poly_key = polygon_identity_key(feat, props, unit_id, boundary, lat, lng)

      {
        macrostrat_id: namespaced_unit_id("gtk_finland", poly_key),
        name: name,
        strat_name: present(props["suite_name"] || props["strat_unit"] || name),
        age: age,
        map_scale: "medium",
        boundary: boundary,
        lithology: {
          "raw" => lith,
          "provider_code" => "gtk_finland",
          "provider_label" => "GTK Finland 200k",
          "ref_source" => "Geological Survey of Finland (GTK) Hakku Bedrock 1:200,000 (CC-BY 4.0)",
          "url" => "https://hakku.gtk.fi/en"
        }.compact
      }
    end

    def lookup_ngu_norway(lat, lng)
      delta = 0.008
      bbox_str = format("%.5f,%.5f,%.5f,%.5f,CRS:84", lng - delta, lat - delta, lng + delta, lat + delta)
      payload = get_json(
        "https://geo.ngu.no",
        "/mapserver/BerggrunnWFS",
        {
          SERVICE: "WFS",
          VERSION: "2.0.0",
          REQUEST: "GetFeature",
          TYPENAMES: "Berggrunn_nasjonal_hovedbergarter",
          SRSNAME: "CRS:84",
          BBOX: bbox_str,
          COUNT: 5,
          OUTPUTFORMAT: "application/json"
        }
      )
      feat, boundary = select_covering_feature_with_boundary(payload, lat, lng)
      return nil unless feat

      props = (feat["properties"].is_a?(Hash) ? feat["properties"] : {}).transform_keys { |k| k.to_s.downcase }
      name = present(props["hovedbergart_tekst"] || props["bergartsinndeling_tekst"] || props["rock_type"] || props["name"])
      return nil unless name

      lith = enrich_multilingual_lithology(present(props["bergart_tekst"] || props["hovedbergart_tekst"] || props["lithology"]) || name)
      age = present(props["dannelsesalder_tekst"] || props["age"])
      unit_id = present(props["lokalid"] || props["objid"]) || name
      poly_key = polygon_identity_key(feat, props, unit_id, boundary, lat, lng)

      {
        macrostrat_id: namespaced_unit_id("ngu_norway", poly_key),
        name: name,
        strat_name: present(props["tektoniskhovedenhet_tekst"] || name),
        age: age,
        map_scale: "medium",
        boundary: boundary,
        lithology: {
          "raw" => lith,
          "provider_code" => "ngu_norway",
          "provider_label" => "NGU Norway N250",
          "ref_source" => "Geological Survey of Norway (NGU) N250 Bedrock (NLOD / CC-BY 4.0)",
          "url" => "https://geo.ngu.no/kart/berggrunn_mobil/"
        }.compact
      }
    end

    def lookup_benelux(lat, lng, material_category)
      if material_category.to_s != "crushed_rock" && lat.between?(50.75, 53.65) && lng.between?(3.35, 7.22)
        delta = 0.005
        bbox_str = format("%.5f,%.5f,%.5f,%.5f", lng - delta, lat - delta, lng + delta, lat + delta)
        payload = get_json(
          "https://service.pdok.nl",
          "/bzk/bro-bodemkaart/wms/v1_0",
          {
            SERVICE: "WMS",
            VERSION: "1.3.0",
            REQUEST: "GetFeatureInfo",
            LAYERS: "soilarea",
            QUERY_LAYERS: "soilarea",
            STYLES: "",
            CRS: "CRS:84",
            BBOX: bbox_str,
            WIDTH: 101,
            HEIGHT: 101,
            I: 50,
            J: 50,
            INFO_FORMAT: "application/geo+json"
          }
        )
        feat, boundary = select_covering_feature_with_boundary(payload, lat, lng)
        if feat
          props = (feat["properties"].is_a?(Hash) ? feat["properties"] : {}).transform_keys { |k| k.to_s.downcase }
          name = present(props["first_soilname"] || props["soilname"] || props["omschrijving"] || props["normal_soilprofile_name"])
          if name
            code = present(props["maparea_id"] || props["soilcode"]) || name
            poly_key = polygon_identity_key(feat, props, code, boundary, lat, lng)
            inferred_lith = classify_dutch_soil_lithology(present(props["lithology"]) || name)
            return {
              macrostrat_id: namespaced_unit_id("pdok_bro_nl", poly_key),
              name: name,
              strat_name: present(props["soilslope"] || "Netherlands Quaternary Surficial Deposits"),
              age: "Quaternary (Holocene–Pleistocene)",
              map_scale: "large",
              boundary: boundary,
              lithology: {
                "raw" => inferred_lith,
                "provider_code" => "pdok_bro_nl",
                "provider_label" => "PDOK BRO 50k",
                "ref_source" => "TNO / PDOK Basisregistratie Ondergrond (BRO) 1:50,000 (CC0 / CC-BY)",
                "url" => "https://www.dinoloket.nl/en/subsurface-models"
              }.compact
            }
          end
        end
      end

      lookup_egdi_surface_geology(lat, lng, provider_label: "DOV / EGDI Benelux", material_category: material_category)
    end

    def classify_dutch_soil_lithology(text)
      down = text.to_s.downcase
      return "peat, organic marsh (#{text})" if down.match?(/\bveen/)
      return "aeolian sand, podzol (#{text})" if down.match?(/podzol|zand|duin/)
      return "loess, silt loam (#{text})" if down.match?(/brik|löss|leem/)
      return "alluvial clay, river loam (#{text})" if down.match?(/ooivaag|rivierklei/)
      return "marine clay, polder clay (#{text})" if down.match?(/poldervaag|zeeklei|knip/)
      return "clay, silty loam (#{text})" if down.match?(/klei|zavel/)

      enrich_multilingual_lithology(text)
    end

    def lookup_egdi_surface_geology(lat, lng, provider_label:, material_category: nil)
      delta = 0.008
      bbox_str = format("%.5f,%.5f,%.5f,%.5f,CRS:84", lng - delta, lat - delta, lng + delta, lat + delta)
      payload = get_json(
        "https://data.geus.dk",
        "/egdi/wfs",
        {
          service: "WFS",
          version: "2.0.0",
          request: "GetFeature",
          typeNames: "gsmlp:MappedFeatureView",
          srsName: "CRS:84",
          bbox: bbox_str,
          count: 5,
          outputFormat: "application/json",
          whoami: "dci-tailor@glazecalcapp.com"
        }
      )
      feat, boundary = select_covering_feature_with_boundary(payload, lat, lng)
      return nil unless feat

      props = (feat["properties"].is_a?(Hash) ? feat["properties"] : {}).transform_keys { |k| k.to_s.downcase }
      name = present(props["name"] || props["specification_name"] || props["lithology"])
      return nil unless name

      lith = present(props["lithology"] || props["representative_lithology_uri"]&.to_s&.split("/")&.last&.tr("_", " "))
      age = present(props["geologic_history"] || props["older_named_age"] || props["age"])
      unit_id = present(props["identifier"] || props["gml_id"]) || name
      poly_key = polygon_identity_key(feat, props, "#{unit_id}:#{material_category}", boundary, lat, lng)

      {
        macrostrat_id: namespaced_unit_id("egdi_europe", poly_key),
        name: name,
        strat_name: name,
        age: age,
        map_scale: "small",
        boundary: boundary,
        lithology: {
          "raw" => enrich_multilingual_lithology(lith || name),
          "descrip" => present(props["description"]),
          "provider_code" => "egdi_europe",
          "provider_label" => provider_label,
          "ref_source" => "EuroGeoSurveys European Geological Data Infrastructure (EGDI / OneGeology)",
          "url" => "https://www.europe-geology.eu/"
        }.compact
      }
    end

    def lookup_kigam_korea(lat, lng)
      api_key = ENV["KIGAM_API_KEY"].to_s.strip.presence
      return nil if api_key.nil? && @connection.nil?

      delta = 0.008
      bbox_str = format("%.5f,%.5f,%.5f,%.5f", lng - delta, lat - delta, lng + delta, lat + delta)
      params = {
        SERVICE: "WMS",
        VERSION: "1.3.0",
        REQUEST: "GetFeatureInfo",
        LAYERS: "geology_250k",
        QUERY_LAYERS: "geology_250k",
        STYLES: "",
        CRS: "CRS:84",
        BBOX: bbox_str,
        WIDTH: 101,
        HEIGHT: 101,
        I: 50,
        J: 50,
        INFO_FORMAT: "application/json"
      }
      params[:key] = api_key if api_key.present?

      payload = get_json("https://data.kigam.re.kr", "/openapi/wms", params)
      feat, boundary = select_covering_feature_with_boundary(payload, lat, lng)
      return nil unless feat

      props = (feat["properties"].is_a?(Hash) ? feat["properties"] : {}).transform_keys { |k| k.to_s.downcase }
      name = present(props["litho_en"] || props["unit_name_en"] || props["rock_en"] || props["name"] || props["lithoname"])
      return nil unless name

      lith = present(props["lithology_en"] || props["rock_en"] || props["litho_en"] || name)
      age = present(props["age_en"] || props["era_en"] || props["geologic_age"])
      unit_id = present(props["code"] || props["gid"]) || name
      poly_key = polygon_identity_key(feat, props, unit_id, boundary, lat, lng)

      {
        macrostrat_id: namespaced_unit_id("kigam_korea", poly_key),
        name: name,
        strat_name: present(props["group_en"] || props["formation_en"] || name),
        age: age,
        map_scale: "medium",
        boundary: boundary,
        lithology: {
          "raw" => enrich_multilingual_lithology(lith),
          "descrip" => present(props["description_en"] || props["descrip"]),
          "provider_code" => "kigam_korea",
          "provider_label" => "KIGAM Korea 250k",
          "ref_source" => "Korea Institute of Geoscience and Mineral Resources (KIGAM) GeoBigData Open Platform",
          "url" => "https://data.kigam.re.kr/"
        }.compact
      }
    end

    def enrich_multilingual_lithology(raw_text)
      str = raw_text.to_s.strip
      return str if str.empty?

      extras = MULTILINGUAL_LITHOLOGY_GLOSSARY.filter_map do |pattern, english_term|
        english_term if str.match?(pattern) && !str.downcase.include?(english_term)
      end
      extras.any? ? "#{str}, #{extras.uniq.join(', ')}" : str
    end

    def polygon_identity_key(feat, props, base_code, boundary, lat, lng)
      return base_code.to_s if boundary.nil?

      explicit_poly_id = present(
        feat["id"] || props["objectid"] || props["gml_id"] || props["lokalid"] ||
        props["objid"] || props["gid"] || props["fid"]
      )
      return "#{base_code}:#{explicit_poly_id}" if explicit_poly_id

      env = boundary.envelope
      if env.respond_to?(:exterior_ring) && env.exterior_ring
        xs = env.exterior_ring.points.map(&:x)
        ys = env.exterior_ring.points.map(&:y)
        return format("%s:%.3f,%.3f", base_code, (ys.min + ys.max) / 2.0, (xs.min + xs.max) / 2.0) if xs.any? && ys.any?
      end
      format("%s:%.3f,%.3f", base_code, lat, lng)
    end

    def select_covering_feature_with_boundary(payload, lat, lng)
      return [ nil, nil ] unless payload.is_a?(Hash)

      features = if payload["features"].is_a?(Array)
        payload["features"].select { |f| f.is_a?(Hash) }
      elsif payload["type"] == "Feature"
        [ payload ]
      else
        []
      end
      return [ nil, nil ] if features.empty?

      pt = geo_factory.point(lng, lat)
      any_valid_polygon_seen = false

      features.each do |feat|
        next unless feat["geometry"].is_a?(Hash)

        geom = decode_geometry(feat["geometry"])
        next unless geom

        any_valid_polygon_seen = true
        if geom.contains?(pt) || geom.intersects?(pt)
          return [ feat, geom ]
        end
      rescue StandardError
        next
      end

      # Never pick a non-covering neighbor polygon when valid polygons were returned!
      return [ nil, nil ] if any_valid_polygon_seen

      # Attribute-only WMS GetFeatureInfo (geometry is nil) returns nil boundary cleanly
      first_attr_only = features.find { |f| f["geometry"].nil? }
      first_attr_only ? [ first_attr_only, nil ] : [ nil, nil ]
    end

    def decode_geometry(raw_geom)
      return nil unless raw_geom.is_a?(Hash)

      decoded = RGeo::GeoJSON.decode(raw_geom, geo_factory: geo_factory)
      return nil if decoded.nil? || (decoded.respond_to?(:empty?) && decoded.empty?)

      case decoded
      when RGeo::Feature::Polygon, RGeo::Feature::MultiPolygon
        valid_wgs84_bounds?(decoded) ? decoded : nil
      end
    rescue StandardError
      nil
    end

    def valid_wgs84_bounds?(geometry)
      env = geometry.envelope
      return false unless env.respond_to?(:exterior_ring) && env.exterior_ring

      pts = env.exterior_ring.points
      pts.any? && pts.all? { |p| p.x.between?(-180.0, 180.0) && p.y.between?(-90.0, 90.0) }
    rescue StandardError
      false
    end

    def namespaced_unit_id(provider, key)
      NAMESPACED_ID_BASE + (Zlib.crc32("#{provider}:#{key}") % NAMESPACED_ID_MOD)
    end

    def present(val)
      str = val.to_s.strip
      str.empty? || str.casecmp("null").zero? || str.casecmp("none").zero? ? nil : str
    end

    def upsert_geologic_unit(data)
      unit = GeologicUnit.find_or_initialize_by(macrostrat_id: data[:macrostrat_id])
      unit.name = data[:name]
      unit.strat_name = data[:strat_name]
      unit.age = data[:age]
      unit.map_scale = data[:map_scale]
      unit.lithology = data[:lithology]
      unit.boundary = data[:boundary]
      unit.save!
      unit
    rescue ActiveRecord::RecordNotUnique
      unit = GeologicUnit.find_by!(macrostrat_id: data[:macrostrat_id])
      unit.update!(
        name: data[:name],
        strat_name: data[:strat_name],
        age: data[:age],
        map_scale: data[:map_scale],
        lithology: data[:lithology],
        boundary: data[:boundary]
      )
      unit
    end
  end
end
