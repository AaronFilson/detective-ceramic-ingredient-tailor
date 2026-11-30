# frozen_string_literal: true

require "faraday"
require "json"
require "rgeo/geo_json"
require "zlib"

module Clients
  # Queries keyless national geological survey OGC APIs / WFS / WMS services when
  # Macrostrat returns nil or coarse continental (>1:1M) polygons in supported regions:
  # - United Kingdom & Ireland: British Geological Survey (BGS) OGC API Features (1:625k Bedrock & Superficial)
  # - Japan: Geological Survey of Japan (GSJ / AIST) Seamless 1:200k English WMS GetFeatureInfo
  # - Australia: Geoscience Australia Surface Geology of Australia WFS
  # - New Zealand: GNS Science QMAP 1:250k WFS
  class InternationalGeologyClient
    class Error < StandardError; end

    NAMESPACED_ID_BASE = 1_500_000_000
    NAMESPACED_ID_MOD = 500_000_000
    DEFAULT_OPEN_TIMEOUT = 4
    DEFAULT_TIMEOUT = 8

    REGIONS = {
      bgs_uk: {
        label: "British Geological Survey (BGS 625k)",
        lat_range: (49.8..61.0),
        lng_range: (-10.8..2.0)
      },
      benelux_pdok: {
        label: "TNO / PDOK BRO & Flanders DOV",
        lat_range: (49.5..53.7),
        lng_range: (2.5..7.3)
      },
      nordics_fennoscandia: {
        label: "Nordic Geological Surveys (SGU / GTK / NGU / GEUS)",
        lat_range: (54.5..71.5),
        lng_range: (4.5..31.6)
      },
      gsj_japan: {
        label: "Geological Survey of Japan (GSJ Seamless 200k)",
        lat_range: (24.0..46.0),
        lng_range: (122.5..146.0)
      },
      ga_australia: {
        label: "Geoscience Australia Surface Geology",
        lat_range: (-44.5..-10.0),
        lng_range: (112.0..154.0)
      },
      gns_nz: {
        label: "GNS Science QMAP 250k",
        lat_range: (-47.5..-34.0),
        lng_range: (166.0..179.0)
      }
    }.freeze

    def self.south_korea_coordinates?(lat, lng)
      la = lat.to_f
      ln = lng.to_f
      (la.between?(33.1, 34.0) && ln.between?(126.0, 127.0)) ||
        (la.between?(34.0, 38.7) && ln.between?(125.5, 129.6) && !(la < 34.8 && ln > 129.1))
    end

    def self.region_for(lat, lng)
      return nil unless lat.is_a?(Numeric) && lng.is_a?(Numeric)

      la = lat.to_f
      ln = lng.to_f
      return :kigam_korea if south_korea_coordinates?(la, ln)

      REGIONS.each do |code, cfg|
        return code if cfg[:lat_range].cover?(la) && cfg[:lng_range].cover?(ln)
      end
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
        lookup_bgs_uk(lat_f, lng_f, material_category)
      when :benelux_pdok
        lookup_benelux(lat_f, lng_f, material_category)
      when :nordics_fennoscandia
        lookup_nordics(lat_f, lng_f, material_category)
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
      body.empty? ? nil : JSON.parse(body)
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
        feat = select_covering_feature(payload, lat, lng)
        next unless feat

        props = feat["properties"].is_a?(Hash) ? feat["properties"] : {}
        name = present(props["lex_d"] || props["lex_rcs_d"] || props["name"] || props["lex"])
        next unless name

        lith = present(props["rcs_d"] || props["lithology"] || props["rcs_x"])
        age = [ present(props["max_period"]), present(props["min_period"]) ].compact.uniq.join(" - ").presence ||
              present(props["age"] || props["era"])
        lex_code = present(props["lex"] || props["lex_rcs_i"] || feat["id"]) || name
        url = present(props["bgsref"] || props["uri"]) || "https://webapps.bgs.ac.uk/lexicon/lexicon.cfm?pub=#{ERB::Util.url_encode(lex_code.to_s.split('-').first.to_s)}"

        return {
          macrostrat_id: namespaced_unit_id("bgs_uk", "#{collection}:#{lex_code}"),
          name: name,
          strat_name: present(props["lex_d"] || props["rank"]),
          age: age || (collection.include?("superficial") ? "Quaternary" : nil),
          map_scale: "medium",
          boundary: decode_geometry(feat["geometry"]) || point_cell_polygon(lat, lng),
          lithology: {
            "raw" => lith || name,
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
      delta = 0.01
      bbox_str = format("%.5f,%.5f,%.5f,%.5f", lng - delta, lat - delta, lng + delta, lat + delta)
      payload = get_json(
        "https://ows.gsj.jp",
        "/ows/seamlessgeology200k_d_en",
        {
          SERVICE: "WMS",
          VERSION: "1.3.0",
          REQUEST: "GetFeatureInfo",
          LAYERS: "area",
          QUERY_LAYERS: "area",
          CRS: "CRS:84",
          BBOX: bbox_str,
          WIDTH: 101,
          HEIGHT: 101,
          I: 50,
          J: 50,
          INFO_FORMAT: "application/json"
        }
      )
      feat = select_covering_feature(payload, lat, lng)
      return nil unless feat

      props = feat["properties"].is_a?(Hash) ? feat["properties"] : feat
      lith = present(props["lithology_en"] || props["lithology"] || props["rock_en"])
      group = present(props["group_en"] || props["formation_en"] || props["name_en"] || props["title"])
      age = present(props["formationAge_en"] || props["age_en"] || props["era_en"])
      symbol = present(props["symbol"] || props["ID"] || feat["id"])
      name = group || lith
      return nil unless name

      {
        macrostrat_id: namespaced_unit_id("gsj_japan", symbol || "#{name}:#{age}"),
        name: name,
        strat_name: group || symbol,
        age: age,
        map_scale: "medium",
        boundary: decode_geometry(feat["geometry"]) || point_cell_polygon(lat, lng),
        lithology: {
          "raw" => lith || name,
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
        "/gis/services/Surface_Geology_of_Australia/MapServer/WFSServer",
        {
          service: "WFS",
          version: "2.0.0",
          request: "GetFeature",
          typeNames: "Surface_Geology_of_Australia:GeologicUnitPolygons1M",
          bbox: bbox_str,
          count: 5,
          outputFormat: "GEOJSON"
        }
      )
      feat = select_covering_feature(payload, lat, lng)
      return nil unless feat

      props = (feat["properties"].is_a?(Hash) ? feat["properties"] : {}).transform_keys { |k| k.to_s.downcase }
      name = present(props["name"] || props["unitname"] || props["mapsymbol"])
      return nil unless name

      lith = present(props["lithology"] || props["descr"] || props["description"])
      age = present(props["geolhist"] || props["age"] || props["rep_age"])
      strat_no = present(props["stratno"] || props["eno"] || feat["id"]) || name

      {
        macrostrat_id: namespaced_unit_id("ga_australia", strat_no),
        name: name,
        strat_name: present(props["stratname"] || name),
        age: age,
        map_scale: "medium",
        boundary: decode_geometry(feat["geometry"]) || point_cell_polygon(lat, lng),
        lithology: {
          "raw" => lith || name,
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
      bbox_str = format("%.5f,%.5f,%.5f,%.5f,CRS:84", lng - delta, lat - delta, lng + delta, lat + delta)
      payload = get_json(
        "https://maps.gns.cri.nz",
        "/gns/wfs",
        {
          service: "WFS",
          version: "2.0.0",
          request: "GetFeature",
          typeNames: "gns:NZL_GNS_250K_geological_units",
          bbox: bbox_str,
          count: 5,
          outputFormat: "application/json"
        }
      )
      feat = select_covering_feature(payload, lat, lng)
      return nil unless feat

      props = (feat["properties"].is_a?(Hash) ? feat["properties"] : {}).transform_keys { |k| k.to_s.downcase }
      name = present(props["stratigraphic_unit_name"] || props["unit_name"] || props["text_code"] || props["map_symbol"])
      return nil unless name

      lith = present(props["main_rock"] || props["rock_class"] || props["rock_group"] || props["description"])
      age = present(props["geological_age"] || props["age"])
      unit_id = present(props["identifier"] || props["text_code"] || feat["id"]) || name

      {
        macrostrat_id: namespaced_unit_id("gns_nz", unit_id),
        name: name,
        strat_name: present(props["stratigraphic_group_name"] || name),
        age: age,
        map_scale: "medium",
        boundary: decode_geometry(feat["geometry"]) || point_cell_polygon(lat, lng),
        lithology: {
          "raw" => lith || name,
          "descrip" => present(props["description"]),
          "provider_code" => "gns_nz",
          "provider_label" => "GNS QMAP 250k",
          "ref_source" => "GNS Science QMAP 1:250,000 Geological Map of New Zealand (CC-BY 4.0)",
          "url" => present(props["uri"]) || "https://data.gns.cri.nz/geology/"
        }.compact
      }
    end

    def lookup_nordics(lat, lng, material_category)
      # 1. Finland GTK WFS (CC-BY 4.0) — east of Gulf of Bothnia / Åland
      if (lat.between?(59.7, 65.6) && lng.between?(19.6, 31.6)) ||
          (lat.between?(65.6, 70.1) && lng.between?(23.9, 31.6))
        gtk = lookup_gtk_finland(lat, lng)
        return gtk if gtk
      end

      # 2. Sweden SGU OGC API - Features (CC-BY 4.0)
      if (lat.between?(55.3, 65.6) && lng.between?(11.0, 19.6)) ||
          (lat.between?(65.6, 69.1) && lng.between?(14.5, 24.2))
        sgu = lookup_sgu_sweden(lat, lng, material_category)
        return sgu if sgu
      end

      # 3. Norway NGU WFS (NLOD / CC-BY 4.0)
      if lat.between?(57.9, 71.5) && lng.between?(4.5, 31.2)
        ngu = lookup_ngu_norway(lat, lng)
        return ngu if ngu
      end

      # 4. Denmark GEUS & Pan-Nordic EGDI 1M WFS fallback (Bornholm, Jutland, Fennoscandia)
      lookup_egdi_surface_geology(lat, lng, provider_label: "GEUS / EGDI Nordics")
    end

    def lookup_sgu_sweden(lat, lng, material_category)
      service_and_collection = if material_category.to_s == "wild_clay"
        [ [ "jordarter25k-100k", "grundlager" ], [ "berggrund", "berggrundsytor" ] ]
      else
        [ [ "berggrund", "berggrundsytor" ], [ "jordarter25k-100k", "grundlager" ] ]
      end

      delta = 0.005
      bbox_str = format("%.5f,%.5f,%.5f,%.5f", lng - delta, lat - delta, lng + delta, lat + delta)

      service_and_collection.each do |service, collection|
        payload = get_json(
          "https://api.sgu.se",
          "/oppnadata/#{service}/ogc/features/v1/collections/#{collection}/items",
          { bbox: bbox_str, limit: 5, f: "application/geo+json" }
        )
        feat = select_covering_feature(payload, lat, lng)
        next unless feat

        props = (feat["properties"].is_a?(Hash) ? feat["properties"] : {}).transform_keys { |k| k.to_s.downcase }
        name = present(props["bergart_tx"] || props["jordart_tx"] || props["litologi"] || props["namn"] || props["name"])
        next unless name

        lith = present(props["litologi"] || props["bergart_tx"] || props["jordart_tx"] || props["beskrivning"])
        age = present(props["alder_tx"] || props["geologisk_alder"] || (service.start_with?("jordarter") ? "Quaternary" : nil))
        unit_id = present(props["objektidentitet"] || props["id"] || feat["id"]) || name

        return {
          macrostrat_id: namespaced_unit_id("sgu_sweden", "#{service}:#{unit_id}"),
          name: name,
          strat_name: present(props["tektonisk_enhet_tx"] || props["lithostrat"] || name),
          age: age,
          map_scale: service.include?("25k") ? "large" : "medium",
          boundary: decode_geometry(feat["geometry"]) || point_cell_polygon(lat, lng),
          lithology: {
            "raw" => lith || name,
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
        "/arcgis/services/GTKTietotuotteet/SuomenKallioperakartta200k/MapServer/WFSServer",
        {
          service: "WFS",
          version: "2.0.0",
          request: "GetFeature",
          typeNames: "SuomenKallioperakartta200k:Kallioperakartta200k",
          bbox: bbox_str,
          count: 5,
          outputFormat: "GEOJSON"
        }
      )
      feat = select_covering_feature(payload, lat, lng)
      return nil unless feat

      props = (feat["properties"].is_a?(Hash) ? feat["properties"] : {}).transform_keys { |k| k.to_s.downcase }
      name = present(props["rock_name_en"] || props["kivilaji"] || props["lithology_en"] || props["strat_unit"] || props["name"])
      return nil unless name

      lith = present(props["lithology_en"] || props["rock_name_en"] || props["kivilaji"])
      age = present(props["age_en"] || props["ika"] || props["era"])
      unit_id = present(props["objectid"] || feat["id"]) || name

      {
        macrostrat_id: namespaced_unit_id("gtk_finland", unit_id),
        name: name,
        strat_name: present(props["suite_name"] || props["strat_unit"] || name),
        age: age,
        map_scale: "medium",
        boundary: decode_geometry(feat["geometry"]) || point_cell_polygon(lat, lng),
        lithology: {
          "raw" => lith || name,
          "provider_code" => "gtk_finland",
          "provider_label" => "GTK Finland 200k",
          "ref_source" => "Geological Survey of Finland (GTK) Hakku Bedrock 1:200,000 (CC-BY 4.0)",
          "url" => "https://hakku.gtk.fi/en"
        }.compact
      }
    end

    def lookup_ngu_norway(lat, lng)
      delta = 0.008
      bbox_str = format("%.5f,%.5f,%.5f,%.5f,EPSG:4326", lat - delta, lng - delta, lat + delta, lng + delta)
      payload = get_json(
        "https://geo.ngu.no",
        "/mapserver/BerggrunnN250WFS",
        {
          SERVICE: "WFS",
          VERSION: "2.0.0",
          REQUEST: "GetFeature",
          TYPENAMES: "Berggrunn_nasjonal_hovedbergarter",
          SRSNAME: "EPSG:4326",
          BBOX: bbox_str,
          COUNT: 5,
          OUTPUTFORMAT: "application/json"
        }
      )
      feat = select_covering_feature(payload, lat, lng)
      return nil unless feat

      props = (feat["properties"].is_a?(Hash) ? feat["properties"] : {}).transform_keys { |k| k.to_s.downcase }
      name = present(props["hovedbergart_tekst"] || props["bergartsinndeling_tekst"] || props["rock_type"] || props["name"])
      return nil unless name

      lith = present(props["bergart_tekst"] || props["hovedbergart_tekst"] || props["lithology"])
      age = present(props[" dannelsesalder_tekst"] || props["dannelsesalder_tekst"] || props["age"])
      unit_id = present(props["lokalid"] || props["objid"] || feat["id"]) || name

      {
        macrostrat_id: namespaced_unit_id("ngu_norway", unit_id),
        name: name,
        strat_name: present(props["tektoniskhovedenhet_tekst"] || name),
        age: age,
        map_scale: "medium",
        boundary: decode_geometry(feat["geometry"]) || point_cell_polygon(lat, lng),
        lithology: {
          "raw" => lith || name,
          "provider_code" => "ngu_norway",
          "provider_label" => "NGU Norway N250",
          "ref_source" => "Geological Survey of Norway (NGU) N250 Bedrock (NLOD / CC-BY 4.0)",
          "url" => "https://geo.ngu.no/kart/berggrunn_mobil/"
        }.compact
      }
    end

    def lookup_benelux(lat, lng, material_category)
      if lat.between?(50.7, 53.7) && lng.between?(3.3, 7.3)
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
            CRS: "CRS:84",
            BBOX: bbox_str,
            WIDTH: 101,
            HEIGHT: 101,
            I: 50,
            J: 50,
            INFO_FORMAT: "application/json"
          }
        )
        feat = select_covering_feature(payload, lat, lng)
        if feat
          props = (feat["properties"].is_a?(Hash) ? feat["properties"] : {}).transform_keys { |k| k.to_s.downcase }
          name = present(props["first_soilname"] || props["soilname"] || props["omschrijving"] || props["normal_soilprofile_name"])
          if name
            code = present(props["maparea_id"] || props["soilcode"] || feat["id"]) || name
            return {
              macrostrat_id: namespaced_unit_id("pdok_bro_nl", code),
              name: name,
              strat_name: present(props["soilslope"] || "Rhine-Meuse-Scheldt Quaternary Delta"),
              age: "Quaternary (Holocene–Pleistocene)",
              map_scale: "large",
              boundary: decode_geometry(feat["geometry"]) || point_cell_polygon(lat, lng),
              lithology: {
                "raw" => present(props["lithology"] || "alluvial clay, loam and sand (#{name})"),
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
          bbox: bbox_str,
          count: 5,
          outputFormat: "application/json"
        }
      )
      feat = select_covering_feature(payload, lat, lng)
      return nil unless feat

      props = (feat["properties"].is_a?(Hash) ? feat["properties"] : {}).transform_keys { |k| k.to_s.downcase }
      name = present(props["name"] || props["specification_name"] || props["lithology"])
      return nil unless name

      lith = present(props["lithology"] || props["representative_lithology_uri"]&.to_s&.split("/")&.last&.tr("_", " "))
      age = present(props["geologic_history"] || props["older_named_age"] || props["age"])
      unit_id = present(props["identifier"] || props["gml_id"] || feat["id"]) || name

      {
        macrostrat_id: namespaced_unit_id("egdi_europe", "#{unit_id}:#{material_category}"),
        name: name,
        strat_name: name,
        age: age,
        map_scale: "medium",
        boundary: decode_geometry(feat["geometry"]) || point_cell_polygon(lat, lng),
        lithology: {
          "raw" => lith || name,
          "descrip" => present(props["description"]),
          "provider_code" => "egdi_europe",
          "provider_label" => provider_label,
          "ref_source" => "EuroGeoSurveys European Geological Data Infrastructure (EGDI / OneGeology)",
          "url" => "https://www.europe-geology.eu/"
        }.compact
      }
    end

    def lookup_kigam_korea(lat, lng)
      delta = 0.008
      bbox_str = format("%.5f,%.5f,%.5f,%.5f", lng - delta, lat - delta, lng + delta, lat + delta)
      payload = get_json(
        "https://data.kigam.re.kr",
        "/ogc/wms",
        {
          SERVICE: "WMS",
          VERSION: "1.3.0",
          REQUEST: "GetFeatureInfo",
          LAYERS: "geology_250k",
          QUERY_LAYERS: "geology_250k",
          CRS: "CRS:84",
          BBOX: bbox_str,
          WIDTH: 101,
          HEIGHT: 101,
          I: 50,
          J: 50,
          INFO_FORMAT: "application/json"
        }
      )
      feat = select_covering_feature(payload, lat, lng)
      return nil unless feat

      props = (feat["properties"].is_a?(Hash) ? feat["properties"] : {}).transform_keys { |k| k.to_s.downcase }
      name = present(props["litho_en"] || props["unit_name_en"] || props["rock_en"] || props["name"] || props["lithoname"])
      return nil unless name

      lith = present(props["lithology_en"] || props["rock_en"] || props["litho_en"] || name)
      age = present(props["age_en"] || props["era_en"] || props["geologic_age"])
      unit_id = present(props["code"] || props["gid"] || feat["id"]) || name

      {
        macrostrat_id: namespaced_unit_id("kigam_korea", unit_id),
        name: name,
        strat_name: present(props["group_en"] || props["formation_en"] || name),
        age: age,
        map_scale: "medium",
        boundary: decode_geometry(feat["geometry"]) || point_cell_polygon(lat, lng),
        lithology: {
          "raw" => lith,
          "descrip" => present(props["description_en"] || props["descrip"]),
          "provider_code" => "kigam_korea",
          "provider_label" => "KIGAM Korea 250k",
          "ref_source" => "Korea Institute of Geoscience and Mineral Resources (KIGAM) GeoBigData Open Platform",
          "url" => "https://data.kigam.re.kr/"
        }.compact
      }
    end

    def select_covering_feature(payload, lat, lng)
      return nil unless payload.is_a?(Hash)

      features = if payload["features"].is_a?(Array)
        payload["features"].select { |f| f.is_a?(Hash) }
      elsif payload["type"] == "Feature"
        [ payload ]
      else
        []
      end
      return nil if features.empty?

      pt = geo_factory.point(lng, lat)
      covering = features.find do |feat|
        geom = decode_geometry(feat["geometry"])
        geom && (geom.contains?(pt) || geom.intersects?(pt))
      rescue StandardError
        false
      end
      covering || features.first
    end

    def decode_geometry(raw_geom)
      return nil unless raw_geom.is_a?(Hash)

      decoded = RGeo::GeoJSON.decode(raw_geom, geo_factory: geo_factory)
      return nil if decoded.nil? || (decoded.respond_to?(:empty?) && decoded.empty?)

      case decoded
      when RGeo::Feature::Polygon, RGeo::Feature::MultiPolygon
        decoded
      end
    rescue StandardError
      nil
    end

    def point_cell_polygon(lat, lng, half_deg = 0.005)
      ring = geo_factory.linear_ring([
        geo_factory.point(lng - half_deg, lat - half_deg),
        geo_factory.point(lng + half_deg, lat - half_deg),
        geo_factory.point(lng + half_deg, lat + half_deg),
        geo_factory.point(lng - half_deg, lat + half_deg),
        geo_factory.point(lng - half_deg, lat - half_deg)
      ])
      geo_factory.polygon(ring)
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
      unit.boundary = data[:boundary] if data[:boundary].present?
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
        boundary: data[:boundary] || unit.boundary
      )
      unit
    end
  end
end
