# frozen_string_literal: true

require "json"

module Ingestion
  # Multi-survey geochemical CSV/TSV importer supporting international national surveys:
  # - EuroGeoSurveys FOREGS / GEMAS (UK, Ireland, Germany, Austria, Switzerland / DACH)
  # - Geoscience Australia OZCHEM / NGSA
  # - GNS Science New Zealand Petlab
  # - Natural Resources Canada (NRCan) / Québec SIGÉOM / BC GSB
  # - Geological Survey of Japan (AIST / GSJ) Geochemical Atlas
  # - Council for Geoscience South Africa & EarthChem / PetDB exports
  class InternationalCsvImporter < BaseCsvImporter
    DEFAULT_SOURCE = "intl_ceramic_atlas"

    ALLOWED_ROW_SOURCES = %w[
      foregs_gemas
      gsi_tellus
      sgu_sweden
      gtk_finland
      ngu_norway
      geus_denmark
      tno_pdok_nl
      kigam_korea
      ga_ozchem
      gns_petlab
      gsj_japan
      nrcan_canada
      earthchem
      intl_ceramic_atlas
      bgs_uk
      bgr_germany
      brgm_france
      dov_belgium
      gba_austria
      swisstopo_ch
      cgs_south_africa
    ].freeze

    # Tellus Ireland / Northern Ireland total WD-XRF header aliases normalized to BaseCsvImporter keys.
    # Aqua-regia partial leach columns (`icp_al_pct`..`icp_ti_pct`) are deliberately excluded so refractory
    # aluminosilicates (feldspar, quartz, rutile) are never imported as artificially depleted whole-rock majors.
    # Ceramic firing LOI (`loi_1000_pct`) takes strict priority over 450°C organic-ashing LOI (`loi_450_pct`).
    TELLUS_HEADER_ALIASES = {
      "xrfs_sio2_pct" => "sio2_xrf_pct",
      "xrfs_al2o3_pct" => "al2o3_xrf_pct",
      "xrfs_fe2o3_pct" => "fe2o3_xrf_pct",
      "xrfs_cao_pct" => "cao_xrf_pct",
      "xrfs_mgo_pct" => "mgo_xrf_pct",
      "xrfs_na2o_pct" => "na2o_xrf_pct",
      "xrfs_k2o_pct" => "k2o_xrf_pct",
      "xrfs_tio2_pct" => "tio2_xrf_pct",
      "xrfs_p2o5_pct" => "p2o5_xrf_pct",
      "xrfs_mno_pct" => "mno_xrf_pct",
      "loi_1000_pct" => "loi_pct",
      "loi_450_pct" => "loi_pct"
    }.freeze

    XRD_COLUMN_PATTERNS = {
      "quartz" => /\A(?:quartz|qtz)(?:_(?:wt_?pct|wt|pct|xrd))*\z/,
      "cristobalite" => /\Acristobalite(?:_(?:wt_?pct|wt|pct|xrd))*\z/,
      "kaolinite" => /\A(?:kaolinite|kaolin)(?:_(?:wt_?pct|wt|pct|xrd))*\z/,
      "halloysite" => /\Ahalloysite(?:_(?:wt_?pct|wt|pct|xrd))*\z/,
      "illite" => /\A(?:illite|muscovite|sericite|mica)(?:_(?:wt_?pct|wt|pct|xrd))*\z/,
      "smectite" => /\A(?:smectite|montmorillonite)(?:_(?:wt_?pct|wt|pct|xrd))*\z/,
      "chlorite" => /\Achlorite(?:_(?:wt_?pct|wt|pct|xrd))*\z/,
      "k_feldspar" => /\A(?:k_feldspar|kfeldspar|orthoclase|microcline)(?:_(?:wt_?pct|wt|pct|xrd))*\z/,
      "plagioclase" => /\A(?:plagioclase|albite|anorthite)(?:_(?:wt_?pct|wt|pct|xrd))*\z/,
      "calcite" => /\Acalcite(?:_(?:wt_?pct|wt|pct|xrd))*\z/,
      "dolomite" => /\Adolomite(?:_(?:wt_?pct|wt|pct|xrd))*\z/
    }.freeze

    protected

    def default_source
      DEFAULT_SOURCE
    end

    def default_sample_media
      "rock_or_clay"
    end

    def external_id_keys
      %w[external_id sample_id site_id igsn eno p_number petlab_id sample_no sample_number lab_id field_id id]
    end

    def rock_type_keys
      %w[rock_type lithology rock_name sample_type unit_name material]
    end

    def sample_media_keys
      %w[sample_media media sample_material horizon]
    end

    def latitude_keys
      LATITUDE_KEYS + %w[lat_gda94 latitude_gda94 latitude_wgs84 wgs84_lat]
    end

    def longitude_keys
      LONGITUDE_KEYS + %w[long_gda94 lon_gda94 longitude_gda94 longitude_wgs84 long_wgs84 lng_wgs84 wgs84_lon wgs84_long]
    end

    private

    def detect_separator(content)
      first_line = content.lines.find { |l| !l.strip.empty? } || ""
      counts = {
        "\t" => first_line.count("\t"),
        ";" => first_line.count(";"),
        "," => first_line.count(",")
      }
      counts.max_by { |_, c| c }.first
    end

    def normalize_row_headers(row)
      base = super
      TELLUS_HEADER_ALIASES.each do |src_key, dst_key|
        if base.key?(src_key) && (!base.key?(dst_key) || base[dst_key].to_s.strip.empty?)
          base[dst_key] = base[src_key]
        end
      end
      base
    end

    def parse_row_attributes(row, row_num, errors)
      attrs = super
      return nil if attrs.nil?

      normalized_row = normalize_row_headers(row)
      row_source = normalized_row["source"].to_s.strip.downcase
      if row_source.present? && ALLOWED_ROW_SOURCES.include?(row_source)
        attrs[:source] = row_source
      end

      if normalized_row["loi_450_pct"].present?
        loi_450 = parse_float(normalized_row["loi_450_pct"], allow_negative: false)
        attrs[:raw_metadata]["loi_450_organic_pct"] = loi_450.round(2) if loi_450
        if normalized_row["loi_1000_pct"].to_s.strip.empty? && normalized_row["loi"].to_s.strip.empty?
          attrs[:raw_metadata]["loi_basis"] = "450C_organic_ashing_only"
        end
      end

      xrd = extract_xrd_mineralogy(normalized_row)
      attrs[:xrd_mineralogy] = xrd
      attrs
    end

    def extract_xrd_mineralogy(normalized_row)
      xrd = {}
      if normalized_row["xrd_mineralogy"].present?
        parsed = JSON.parse(normalized_row["xrd_mineralogy"].to_s) rescue nil
        if parsed.is_a?(Hash)
          parsed.each do |k, v|
            num = parse_float(v, allow_negative: false)
            xrd[k.to_s.strip.downcase] = num.round(2) if num&.positive?
          end
        end
      end
      json_keys = xrd.keys.index_with(true)

      normalized_row.each do |key, raw_val|
        val = parse_float(raw_val, allow_negative: false)
        next unless val&.positive?

        XRD_COLUMN_PATTERNS.each do |mineral, pattern|
          next if json_keys.key?(mineral)

          if key.match?(pattern)
            xrd[mineral] = (xrd[mineral].to_f + val).round(2)
            break
          end
        end
      end

      xrd
    end
  end
end
