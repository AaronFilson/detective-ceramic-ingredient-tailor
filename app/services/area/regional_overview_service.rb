# frozen_string_literal: true

module Area
  # Fetches strictly factual regional background for the "Find in my area" flow:
  # mapped geologic polygon, regional soil profile (when searching for clay/soil),
  # published historical geochemical samples (with observed variability ranges), and
  # documented mineral occurrences / historic quarries. Never predicts sample chemistry.
  class RegionalOverviewService
    Result = Struct.new(
      :lat,
      :lng,
      :geologic_unit,
      :soil_profile,
      :reference_assays,
      :other_reference_assays,
      :reference_radius_km,
      :variability_summary,
      :variability_rock_types,
      :variability_excluded_sio2_count,
      :variability_scope_label,
      :mineral_occurrences,
      :other_mineral_occurrences,
      :occurrence_radius_km,
      keyword_init: true
    )

    PRIMARY_RADIUS_METERS = 100_000
    EXPANDED_RADIUS_METERS = 250_000
    MAX_RECORDS = 15

    TARGET_PATTERNS = {
      "clay_for_pottery" => /\b(?:clay|soil|shale|mudstone|silt|kaolin|bentonit|alluvi|glacial|loess|till|marl|laterit|argill|ball[\s_-]*clay|fire[\s_-]*clay|halloysit|illit|smectit)\w*/i,
      "clay_for_slip" => /\b(?:clay|soil|shale|mudstone|silt|kaolin|alluvi|ochre|laterit|hematit|iron|argill|slip)\w*/i,
      "rock_for_glaze" => /\b(?:granit|basalt|pegmatit|rhyolit|feldspar|syenit|andesit|anorthosit|gabbro|diorit|dacit|limestone|dolomit|marble|pumic|tephra|ash|volcanic|amphibolit|diabas|nephelin|cornwall|petuntse|stone|gneiss|schist|plagioclase|microcline|orthoclase|albite|calcite)\w*/i,
      "feldspar_flux" => /\b(?:feldspar|pegmatit|granit|basalt|syenit|nephelin|anorthosit|rhyolit|pumic|tephra|ash|volcanic|cornwall|petuntse|plagioclase|microcline|orthoclase|albite|spodumen|petalit|lepidolit)\w*/i,
      "silica_grog" => /\b(?:quartz|silica|sand|sandstone|quartzite|chert|flint|grog|gravel|pegmatit)\w*/i,
      "colorant_ochre" => /\b(?:iron|ochre|hematit|goethit|limonit|mangan|gossan|magnetit|cobalt|copper|chrom|ilmenit|rutile|pigment|umber|sienna|basalt|laterit)\w*/i
    }.freeze

    def self.call(lat:, lng:, include_soil: true, material_category: nil, target: nil)
      new(lat: lat, lng: lng, include_soil: include_soil, material_category: material_category, target: target).call
    end

    def self.lookup_geologic_unit_for(lat:, lng:, material_category: "wild_clay", fast: false)
      new(lat: lat, lng: lng, include_soil: false, material_category: material_category).lookup_geologic_unit(fast: fast)
    end

    def initialize(lat:, lng:, include_soil: true, material_category: nil, target: nil)
      @lat = Float(lat)
      @lng = Float(lng)
      @include_soil = !!include_soil
      @material_category = material_category.presence || (@include_soil ? "wild_clay" : "crushed_rock")
      @target = target.presence
    end

    def call
      geologic_unit = lookup_geologic_unit
      soil_profile = @include_soil ? lookup_soil_profile : nil
      matched_assays, other_assays, assay_radius_km = lookup_reference_assays
      matched_occurrences, other_occurrences, occ_radius_km = lookup_mineral_occurrences

      variability_pool = if matched_assays.size >= 2
        matched_assays
      else
        (matched_assays + other_assays).first(MAX_RECORDS)
      end
      variability, rock_types, excluded_sio2_count = compute_variability_summary(variability_pool)
      scope_label = if variability.present?
        if @target.present? && @target != "other" && matched_assays.size >= 2
          Guidance::MaterialCatalog.find_target_info(@target)[:short_label].downcase
        else
          "all nearby formations"
        end
      end

      Result.new(
        lat: @lat,
        lng: @lng,
        geologic_unit: geologic_unit,
        soil_profile: soil_profile,
        reference_assays: matched_assays,
        other_reference_assays: other_assays,
        reference_radius_km: assay_radius_km,
        variability_summary: variability,
        variability_rock_types: rock_types,
        variability_excluded_sio2_count: excluded_sio2_count,
        variability_scope_label: scope_label,
        mineral_occurrences: matched_occurrences,
        other_mineral_occurrences: other_occurrences,
        occurrence_radius_km: occ_radius_km
      )
    end

    def lookup_geologic_unit(fast: false)
      cached = GeologicUnit.best_covering_for(@lat, @lng, material_category: @material_category)
      if cached.present? && (
        cached.macrostrat_id.to_i >= Clients::InternationalGeologyClient::NAMESPACED_ID_BASE ||
        !%w[small tiny].include?(cached.map_scale.to_s.downcase)
      )
        return cached
      end

      macrostrat_opts = fast ? { open_timeout: 2, timeout: 3, max_retries: 0 } : {}
      intl_opts = fast ? { open_timeout: 2, timeout: 3 } : {}

      unit = Clients::MacrostratClient.lookup(lat: @lat, lng: @lng, material_category: @material_category, **macrostrat_opts)
      if (unit.nil? || %w[small tiny].include?(unit.map_scale.to_s.downcase)) &&
          defined?(Clients::InternationalGeologyClient) &&
          Clients::InternationalGeologyClient.supported_coordinates?(@lat, @lng)
        intl = Clients::InternationalGeologyClient.lookup(
          lat: @lat,
          lng: @lng,
          material_category: @material_category,
          **intl_opts
        )
        unit = intl if intl.present?
      end
      unit || cached
    rescue StandardError => e
      Rails.logger.warn("[Area::RegionalOverviewService] Geologic lookup skipped (#{e.class}): #{e.message}")
      cached
    end

    private

    def lookup_soil_profile
      cached = SoilProfile.within_radius(@lat, @lng, 250).ordered_by_distance(@lat, @lng).first
      return cached if cached.present?

      profile = if Locations::Directory.us_coordinates?(@lat, @lng) && defined?(Clients::UsdaSsurgoClient)
        Clients::UsdaSsurgoClient.lookup(lat: @lat, lng: @lng)
      end
      profile ||= Clients::IsricSoilgridsClient.lookup(lat: @lat, lng: @lng) if defined?(Clients::IsricSoilgridsClient)
      profile
    rescue StandardError => e
      Rails.logger.warn("[Area::RegionalOverviewService] Soil lookup skipped (#{e.class}): #{e.message}")
      nil
    end

    def lookup_reference_assays
      base = ReferenceAssay.publicly_visible.where.not(location: nil)
      records = base.within_radius(@lat, @lng, PRIMARY_RADIUS_METERS)
        .with_distance_from(@lat, @lng)
        .ordered_by_distance(@lat, @lng)
        .limit(MAX_RECORDS * 2)
        .to_a
      radius_km = 100

      if records.empty?
        records = base.within_radius(@lat, @lng, EXPANDED_RADIUS_METERS)
          .with_distance_from(@lat, @lng)
          .ordered_by_distance(@lat, @lng)
          .limit(MAX_RECORDS * 2)
          .to_a
        radius_km = 250
      end

      partition_records(records, radius_km) { |assay| matches_target_assay?(assay) }
    end

    def lookup_mineral_occurrences
      base = MineralOccurrence.where.not(location: nil)
      records = base.within_radius(@lat, @lng, PRIMARY_RADIUS_METERS)
        .with_distance_from(@lat, @lng)
        .ordered_by_distance(@lat, @lng)
        .limit(MAX_RECORDS * 2)
        .to_a
      radius_km = 100

      if records.empty?
        records = base.within_radius(@lat, @lng, EXPANDED_RADIUS_METERS)
          .with_distance_from(@lat, @lng)
          .ordered_by_distance(@lat, @lng)
          .limit(MAX_RECORDS * 2)
          .to_a
        radius_km = 250
      end

      partition_records(records, radius_km) { |occ| matches_target_occurrence?(occ) }
    end

    def partition_records(records, radius_km)
      return [ records.first(MAX_RECORDS), [], radius_km ] if @target.blank? || @target == "other" || TARGET_PATTERNS[@target].nil?

      matched, other = records.partition { |rec| yield(rec) }
      [ matched.first(MAX_RECORDS), other.first(MAX_RECORDS), radius_km ]
    end

    def matches_target_assay?(assay)
      pattern = TARGET_PATTERNS[@target]
      return true unless pattern

      meta = assay.raw_metadata.is_a?(Hash) ? assay.raw_metadata : {}
      haystack = [
        assay.rock_type,
        assay.sample_media,
        meta["sample_title"],
        meta["formation"],
        meta["FORMATION"],
        meta["ceramic_role"],
        assay.xrd_mineralogy.is_a?(Hash) ? assay.xrd_mineralogy.keys.join(" ") : nil
      ].compact.join(" ")

      haystack.match?(pattern)
    end

    def matches_target_occurrence?(occ)
      pattern = TARGET_PATTERNS[@target]
      return true unless pattern

      meta = occ.raw_metadata.is_a?(Hash) ? occ.raw_metadata : {}
      haystack = [
        occ.name,
        occ.deposit_type,
        Array(occ.commodities).join(" "),
        Array(occ.minerals).join(" "),
        meta["ceramic_role"]
      ].compact.join(" ")

      haystack.match?(pattern)
    end

    def compute_variability_summary(assays)
      return [ nil, [], 0 ] if assays.size < 2

      excluded_sio2_count = assays.count(&:sio2_reconstructed?)
      rock_types = assays.filter_map { |a| a.rock_type.presence&.tr("_", " ") }.uniq.first(6)

      spread = %w[SiO2 Al2O3 Fe2O3 CaO].each_with_object({}) do |oxide, acc|
        eligible = oxide == "SiO2" ? assays.reject(&:sio2_reconstructed?) : assays
        vals = eligible.filter_map { |a| a.oxide_value(oxide) }.select(&:positive?)
        next if vals.size < 2

        acc[oxide] = { min: vals.min.round(1), max: vals.max.round(1) }
      end.presence

      [ spread, rock_types, excluded_sio2_count ]
    end
  end
end
