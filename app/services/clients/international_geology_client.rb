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

    def self.region_for(lat, lng)
      return nil unless lat.is_a?(Numeric) && lng.is_a?(Numeric)

      la = lat.to_f
      ln = lng.to_f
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
