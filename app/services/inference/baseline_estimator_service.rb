# frozen_string_literal: true

module Inference
  class BaselineEstimatorService
    Result = Struct.new(
      :oxide_ranges,
      :oxides,
      :minor_oxides,
      :trace_elements_ppm,
      :confidence_score,
      :sample_count,
      :kish_n_eff,
      :unique_spatial_cells,
      :search_radius_meters,
      :strategy,
      :reasoning_log,
      :matched_assay_ids,
      keyword_init: true
    )

    LOCAL_RADIUS_METERS = 15_000
    REGIONAL_RADIUS_METERS = 50_000
    MAX_CATCHMENT_AREA_SQ_KM = 25_000.0
    MAX_CATCHMENT_RADIUS_METERS = 150_000
    MIN_POLYGON_MATCHES = 3
    MIN_SPATIAL_MATCHES = 5
    MAX_GLOBAL_ASSAYS = 500
    RANGE_PRECISION = 3
    OXIDE_PRECISION = 2
    MINOR_OXIDE_MIN_WT_PCT = 0.01
    MINOR_OXIDE_PRECISION = 4
    MINOR_OXIDE_FULL_COVERAGE_RATIO = 0.20
    TRACE_ELEMENT_PRECISION = 1
    TRACE_ELEMENT_QUANTILE = 0.75
    CELL_DECLUSTER_DEG = 0.0025
    CODA_ZERO_REPLACEMENT = 0.005
    FUZZED_COORDINATE_UNCERTAINTY_KM = 2.0

    VERIFIED_LAB_SOURCES = %w[community_verified_xrf community_verified_icpms].freeze
    NATIONAL_SURVEY_LAB_SOURCES = %w[
      foregs_gemas gsi_tellus sgu_sweden gtk_finland ngu_norway geus_denmark
      tno_pdok_nl kigam_korea ga_ozchem gns_petlab gsj_japan nrcan_canada
      cgs_south_africa bgs_uk bgr_germany brgm_france dov_belgium gba_austria swisstopo_ch
    ].freeze
    AUTHORITATIVE_LAB_DB_SOURCES = (%w[usgs_ds801 earthchem georoc navdat] + NATIONAL_SURVEY_LAB_SOURCES).freeze
    ANHYDROUS_IGNEOUS_SOURCES = %w[georoc navdat earthchem].freeze
    AUTHORITATIVE_MINOR_SOURCES = (VERIFIED_LAB_SOURCES + %w[usgs_ds801] + NATIONAL_SURVEY_LAB_SOURCES).freeze
    VERIFIED_SOURCE_WEIGHT = 2.5
    PXRF_SOURCE_WEIGHT = 1.35
    AUTHORITATIVE_DB_SOURCE_WEIGHT = 1.35
    PREFERRED_LITHOLOGY_WEIGHT = 1.8
    UPSTREAM_CATCHMENT_WEIGHT = 1.6
    IDW_SMOOTHING_KM = 2.0
    IDW_POWER = 1.25

    SOIL_CACO3_THRESHOLD_PCT = 2.0
    SOIL_CACO3_CONSERVATIVE_SCALE = 0.5
    SOIL_CACO3_MAX_CAO_BASE = 6.0
    SOIL_CACO3_CAO_RATIO = 0.56
    SOIL_CACO3_LOI_RATIO = 0.44
    SOIL_CLAY_THRESHOLD_PCT = 35.0
    SOIL_CLAY_AL2O3_BOOST = 1.5
    SOIL_CLAY_LOI_BOOST = 1.0

    CATEGORY_ROCK_TYPES = {
      "wild_clay" => %w[
        glacial_clay alluvial_clay marine_clay kaolin_clay
        shale siltstone clay mudstone claystone ball_clay
        fire_clay stoneware_clay earthenware_clay ferruginous_clay loess marl
      ].freeze,
      "crushed_rock" => %w[
        basalt andesite granite granodiorite rhyolite gabbro limestone
        diorite dacite diabase dolerite dolomite marble gneiss schist
        slate quartzite sandstone feldspar pegmatite syenite nepheline_syenite
        anorthosite tuff pumice obsidian scoria perlite peridotite serpentinite dunite
      ].freeze,
      "wood_ash" => %w[
        wood_ash ash plant_ash
      ].freeze,
      "other" => [].freeze
    }.freeze

    # Petrogenetically compatible rock families so incompatible end-members
    # (e.g. felsic granite + feldspathoid nepheline syenite + mafic basalt + calcitic limestone) are never pooled.
    PETROGENETIC_ROCK_FAMILIES = {
      felsic: %w[granite granodiorite rhyolite dacite pegmatite feldspar tuff pumice obsidian perlite gneiss].freeze,
      feldspathoidal: %w[nepheline_syenite syenite].freeze,
      anorthositic: %w[anorthosite].freeze,
      intermediate: %w[andesite diorite dacite].freeze,
      mafic: %w[basalt gabbro diabase dolerite scoria].freeze,
      ultramafic: %w[peridotite serpentinite dunite].freeze,
      calcitic_carbonate: %w[limestone marble].freeze,
      dolomitic_carbonate: %w[dolomite].freeze,
      siliciclastic: %w[sandstone quartzite slate schist].freeze
    }.freeze

    LITHOLOGY_KEYWORD_RULES = [
      [ /\b(?:kaolin\w*|china\s+clay|halloysit\w*|residual\s+clay|bauxite|laterite)\b/i, %w[kaolin_clay] ],
      [ /\b(?:ball\s+clay)\b/i, %w[ball_clay kaolin_clay stoneware_clay] ],
      [ /\b(?:stoneware\s+clay)\b/i, %w[stoneware_clay ball_clay fire_clay clay] ],
      [ /\b(?:fire\s*clay|underclay|seat[\s-]?earth|refractory\s+clay)\b/i, %w[fire_clay kaolin_clay stoneware_clay] ],
      [ /\b(?:ferruginous\s+clay|terra\s+rossa|ochre|red\s+clay|iron[\s-]?rich\s+clay)\b/i, %w[ferruginous_clay earthenware_clay alluvial_clay clay] ],
      [ /\b(?:marl\w*|calcareous\s+clay|mergel)\b/i, %w[marl marine_clay glacial_clay] ],
      [ /\b(?:glacial|till|drift|moraine|outwash|glaciolacustrine|lacustrine)\b/i, %w[glacial_clay marine_clay alluvial_clay clay] ],
      [ /\b(?:glaciomarine|marine|estuar\w*|tidal)\b/i, %w[marine_clay glacial_clay clay shale] ],
      [ /\b(?:alluvi\w*|fluvial|river|floodplain|delta\w*|terrace)\b/i, %w[alluvial_clay glacial_clay clay siltstone] ],
      [ /\b(?:siltstone|silt)\b/i, %w[siltstone shale alluvial_clay] ],
      [ /\b(?:shale|mudstone|claystone|argill\w*)\b/i, %w[shale siltstone mudstone clay] ],
      [ /\b(?:clay|mud|loam|loess)\b/i, %w[glacial_clay alluvial_clay marine_clay kaolin_clay clay mudstone shale] ],
      [ /\b(?:ultramafic|peridotit\w*|serpentinit\w*|dunit\w*|pyroxenit\w*|ophiolit\w*)\b/i, %w[peridotite serpentinite dunite] ],
      [ /\b(?:nepheline\s+syenit\w*|foyait\w*|phonolit\w*|feldspathoid\w*)\b/i, %w[nepheline_syenite] ],
      [ /\b(?:anorthosit\w*|labradorit\w*)\b/i, %w[anorthosite] ],
      [ /\b(?:basalt\w*|mafic|diabase|dolerite|scoria|trap|norit\w*)\b/i, %w[basalt gabbro diabase dolerite scoria] ],
      [ /\b(?:gabbro\w*)\b/i, %w[gabbro basalt] ],
      [ /\b(?:andesit\w*|lahar|diorit\w*)\b/i, %w[andesite diorite] ],
      [ /\b(?:dacit\w*|granodiorit\w*|tonalit\w*|monzonit\w*|batholith|pluton\w*)\b/i, %w[granodiorite dacite granite] ],
      [ /\b(?:granit\w*|pegmatit\w*|feldspar|(?<!nepheline\s)syenit\w*|gneiss)\b/i, %w[granite granodiorite pegmatite feldspar] ],
      [ /\b(?:rhyolit\w*|obsidian|pumice|tuff|ignimbrite|ash[\s-]?flow|perlit\w*)\b/i, %w[rhyolite tuff pumice obsidian perlite] ],
      [ /\b(?:dolomit\w*|dolostone)\b/i, %w[dolomite] ],
      [ /\b(?:limestone|calcite|chalk|travertine)\b/i, %w[limestone] ],
      [ /\b(?:marble|carbonat\w*)\b/i, %w[limestone dolomite marble] ],
      [ /\b(?:volcanic|extrusive|lava)\b/i, %w[basalt andesite rhyolite] ],
      [ /\b(?:wood\s*ash|plant\s*ash)\b/i, %w[wood_ash ash] ]
    ].freeze

    GENERIC_LITHOLOGY_STOPWORDS = %w[
      rock rocks unit units formation member group bed beds
      sedimentary igneous metamorphic unconsolidated surficial
      deposit deposits material materials major minor incidental
      unclassified unknown none other mixed undifferentiated
      sand gravel pebble cobble boulder
    ].freeze

    TIER_BASE_CONFIDENCE = {
      same_unit_polygon: 0.62,
      upstream_catchment: 0.58,
      local_15km: 0.55,
      regional_50km: 0.42,
      regional_50km_unfiltered: 0.30,
      lithology_global: 0.25,
      category_default: 0.15
    }.freeze

    # Realistic ceramic geological defaults (medians sum to 100.0%).
    CATEGORY_DEFAULT_RANGES = {
      "wild_clay" => {
        "SiO2"  => { "min" => 48.0, "q1" => 55.0, "median" => 59.0, "q3" => 63.0, "max" => 70.0, "iqr" => 8.0 },
        "Al2O3" => { "min" => 12.0, "q1" => 15.5, "median" => 17.5, "q3" => 21.0, "max" => 32.0, "iqr" => 5.5 },
        "Fe2O3" => { "min" => 1.0,  "q1" => 3.5,  "median" => 5.5,  "q3" => 7.5,  "max" => 10.5, "iqr" => 4.0 },
        "CaO"   => { "min" => 0.3,  "q1" => 1.0,  "median" => 2.5,  "q3" => 4.5,  "max" => 9.0,  "iqr" => 3.5 },
        "MgO"   => { "min" => 0.3,  "q1" => 1.2,  "median" => 2.0,  "q3" => 3.0,  "max" => 5.0,  "iqr" => 1.8 },
        "Na2O"  => { "min" => 0.2,  "q1" => 1.0,  "median" => 1.8,  "q3" => 2.5,  "max" => 4.0,  "iqr" => 1.5 },
        "K2O"   => { "min" => 0.5,  "q1" => 1.8,  "median" => 2.5,  "q3" => 3.2,  "max" => 5.0,  "iqr" => 1.4 },
        "TiO2"  => { "min" => 0.3,  "q1" => 0.6,  "median" => 0.85, "q3" => 1.1,  "max" => 1.8,  "iqr" => 0.5 },
        "P2O5"  => { "min" => 0.05, "q1" => 0.1,  "median" => 0.2,  "q3" => 0.3,  "max" => 0.6,  "iqr" => 0.2 },
        "MnO"   => { "min" => 0.02, "q1" => 0.06, "median" => 0.15, "q3" => 0.25, "max" => 0.5,  "iqr" => 0.19 },
        "LOI"   => { "min" => 3.5,  "q1" => 5.5,  "median" => 8.0,  "q3" => 10.5, "max" => 14.0, "iqr" => 5.0 }
      }.freeze,
      "crushed_rock" => {
        "SiO2"  => { "min" => 48.0, "q1" => 55.0, "median" => 61.5, "q3" => 68.0, "max" => 75.0, "iqr" => 13.0 },
        "Al2O3" => { "min" => 12.0, "q1" => 14.5, "median" => 16.0, "q3" => 17.5, "max" => 20.0, "iqr" => 3.0 },
        "Fe2O3" => { "min" => 1.5,  "q1" => 3.5,  "median" => 6.0,  "q3" => 9.5,  "max" => 14.0, "iqr" => 6.0 },
        "CaO"   => { "min" => 1.0,  "q1" => 3.0,  "median" => 5.5,  "q3" => 8.5,  "max" => 12.0, "iqr" => 5.5 },
        "MgO"   => { "min" => 0.5,  "q1" => 1.5,  "median" => 3.0,  "q3" => 5.0,  "max" => 8.0,  "iqr" => 3.5 },
        "Na2O"  => { "min" => 1.5,  "q1" => 2.5,  "median" => 3.4,  "q3" => 4.2,  "max" => 5.5,  "iqr" => 1.7 },
        "K2O"   => { "min" => 0.5,  "q1" => 1.4,  "median" => 2.4,  "q3" => 3.8,  "max" => 5.5,  "iqr" => 2.4 },
        "TiO2"  => { "min" => 0.2,  "q1" => 0.5,  "median" => 0.85, "q3" => 1.4,  "max" => 2.5,  "iqr" => 0.9 },
        "P2O5"  => { "min" => 0.05, "q1" => 0.12, "median" => 0.22, "q3" => 0.35, "max" => 0.6,  "iqr" => 0.23 },
        "MnO"   => { "min" => 0.04, "q1" => 0.08, "median" => 0.13, "q3" => 0.18, "max" => 0.3,  "iqr" => 0.1 },
        "LOI"   => { "min" => 0.2,  "q1" => 0.5,  "median" => 1.0,  "q3" => 1.8,  "max" => 4.0,  "iqr" => 1.3 }
      }.freeze,
      "wood_ash" => {
        "SiO2"  => { "min" => 2.0,  "q1" => 6.0,  "median" => 10.5, "q3" => 18.0, "max" => 30.0, "iqr" => 12.0 },
        "Al2O3" => { "min" => 0.5,  "q1" => 1.2,  "median" => 2.2,  "q3" => 4.0,  "max" => 8.0,  "iqr" => 2.8 },
        "Fe2O3" => { "min" => 0.3,  "q1" => 0.8,  "median" => 1.5,  "q3" => 2.8,  "max" => 5.0,  "iqr" => 2.0 },
        "CaO"   => { "min" => 25.0, "q1" => 35.0, "median" => 42.0, "q3" => 50.0, "max" => 60.0, "iqr" => 15.0 },
        "MgO"   => { "min" => 2.0,  "q1" => 4.0,  "median" => 6.5,  "q3" => 9.0,  "max" => 14.0, "iqr" => 5.0 },
        "Na2O"  => { "min" => 0.2,  "q1" => 0.6,  "median" => 1.2,  "q3" => 2.0,  "max" => 4.0,  "iqr" => 1.4 },
        "K2O"   => { "min" => 2.0,  "q1" => 5.0,  "median" => 8.5,  "q3" => 12.0, "max" => 18.0, "iqr" => 7.0 },
        "TiO2"  => { "min" => 0.02, "q1" => 0.06, "median" => 0.15, "q3" => 0.3,  "max" => 0.6,  "iqr" => 0.24 },
        "P2O5"  => { "min" => 1.0,  "q1" => 2.5,  "median" => 4.5,  "q3" => 7.0,  "max" => 11.0, "iqr" => 4.5 },
        "MnO"   => { "min" => 0.1,  "q1" => 0.4,  "median" => 0.95, "q3" => 1.8,  "max" => 3.5,  "iqr" => 1.4 },
        "LOI"   => { "min" => 10.0, "q1" => 16.0, "median" => 22.0, "q3" => 28.0, "max" => 38.0, "iqr" => 12.0 }
      }.freeze,
      "other" => {
        "SiO2"  => { "min" => 45.0, "q1" => 54.0, "median" => 60.0, "q3" => 66.0, "max" => 75.0, "iqr" => 12.0 },
        "Al2O3" => { "min" => 10.0, "q1" => 14.0, "median" => 16.5, "q3" => 19.5, "max" => 28.0, "iqr" => 5.5 },
        "Fe2O3" => { "min" => 1.0,  "q1" => 3.0,  "median" => 5.5,  "q3" => 8.0,  "max" => 12.0, "iqr" => 5.0 },
        "CaO"   => { "min" => 0.5,  "q1" => 2.0,  "median" => 4.0,  "q3" => 7.0,  "max" => 12.0, "iqr" => 5.0 },
        "MgO"   => { "min" => 0.5,  "q1" => 1.5,  "median" => 2.5,  "q3" => 4.0,  "max" => 7.0,  "iqr" => 2.5 },
        "Na2O"  => { "min" => 0.5,  "q1" => 1.5,  "median" => 2.5,  "q3" => 3.5,  "max" => 5.0,  "iqr" => 2.0 },
        "K2O"   => { "min" => 0.5,  "q1" => 1.5,  "median" => 2.5,  "q3" => 3.5,  "max" => 5.0,  "iqr" => 2.0 },
        "TiO2"  => { "min" => 0.2,  "q1" => 0.5,  "median" => 0.85, "q3" => 1.2,  "max" => 2.0,  "iqr" => 0.7 },
        "P2O5"  => { "min" => 0.05, "q1" => 0.1,  "median" => 0.2,  "q3" => 0.35, "max" => 0.7,  "iqr" => 0.25 },
        "MnO"   => { "min" => 0.02, "q1" => 0.07, "median" => 0.15, "q3" => 0.22, "max" => 0.4,  "iqr" => 0.15 },
        "LOI"   => { "min" => 0.5,  "q1" => 2.5,  "median" => 5.3,  "q3" => 8.5,  "max" => 14.0, "iqr" => 6.0 }
      }.freeze
    }.freeze

    def self.call(user_sample)
      new(user_sample).call
    end

    def initialize(user_sample)
      @user_sample = user_sample
      @reasoning_log = []
    end

    def call
      raise ArgumentError, "user_sample is required" if @user_sample.nil?

      category = (@user_sample.material_category || "other").to_s
      lithology_terms = Array(@user_sample.geologic_unit&.lithology_terms)
      lat = @user_sample.latitude
      lng = @user_sample.longitude

      filter_plan = build_filter_plan(category, lithology_terms)
      log_context(category, lithology_terms, lat, lng)

      matched_assays, strategy, search_radius = execute_tiered_search(
        lat: lat,
        lng: lng,
        category: category,
        filter_plan: filter_plan
      )

      if strategy == :category_default || matched_assays.empty?
        build_default_result(category)
      else
        build_assay_result(
          assays: matched_assays,
          strategy: strategy,
          search_radius: search_radius,
          category: category,
          filter_plan: filter_plan
        )
      end
    end

    private

    def log_context(category, lithology_terms, lat, lng)
      unit = @user_sample.geologic_unit
      unit_desc = unit ? "#{unit.name || "Unit ##{unit.macrostrat_id}"} (#{lithology_terms.any? ? lithology_terms.first(5).join(", ") : "no lithology terms"})" : "none"
      coord_desc = coordinates_present?(lat, lng) ? format("(%.4f, %.4f)", lat, lng) : "unset"
      @reasoning_log << "Baseline query initialized for category '#{category}' at #{coord_desc}; geologic unit: #{unit_desc}."
    end

    def coordinates_present?(lat, lng)
      lat.is_a?(Numeric) && lng.is_a?(Numeric) && lat.between?(-90.0, 90.0) && lng.between?(-180.0, 180.0)
    end

    def build_filter_plan(category, lithology_terms)
      category_types = CATEGORY_ROCK_TYPES.fetch(category, [])
      lithology_types = map_lithology_terms_to_rock_types(lithology_terms)
      substring_tokens = extract_substring_tokens(lithology_terms, category_types)

      preferred_types =
        if lithology_types.any? && category_types.any?
          lithology_types & category_types
        elsif lithology_types.any?
          lithology_types
        else
          []
        end

      {
        preferred_types: preferred_types.uniq,
        category_types: category_types.uniq,
        lithology_types: lithology_types.uniq,
        substring_tokens: substring_tokens
      }
    end

    def map_lithology_terms_to_rock_types(terms)
      matched = []
      terms.each do |term|
        text = term.to_s.downcase
        LITHOLOGY_KEYWORD_RULES.each do |pattern, rock_types|
          matched.concat(rock_types) if text.match?(pattern)
        end
      end
      matched.uniq
    end

    def extract_substring_tokens(terms, category_types)
      tokens = terms
        .flat_map { |term| term.to_s.downcase.scan(/[a-z][a-z_]{3,}/) }
        .reject { |token| GENERIC_LITHOLOGY_STOPWORDS.include?(token) }
        .uniq

      return tokens if category_types.empty?

      tokens.select do |token|
        mapped = map_lithology_terms_to_rock_types([ token ])
        mapped.empty? || (mapped & category_types).any?
      end
    end

    def execute_tiered_search(lat:, lng:, category:, filter_plan:)
      has_coords = coordinates_present?(lat, lng)
      unit = @user_sample.geologic_unit

      # Tier 0: Exact mapped GeologicUnit polygon (ST_Covers) so fault/batholith contacts are respected
      if unit&.boundary.present? && category != "wood_ash"
        poly_scope = polygon_spatial_scope(unit.boundary, lat: lat, lng: lng, has_coords: has_coords)
        tier0 = match_filtered_in_scope(poly_scope, filter_plan, min_count: MIN_POLYGON_MATCHES, category: category)
        if tier0[:assays].size >= MIN_POLYGON_MATCHES
          unit_label = unit.name.presence || unit.strat_name.presence || "Unit ##{unit.macrostrat_id}"
          @reasoning_log << "Tier 0 hit (mapped geologic unit polygon '#{unit_label}', #{tier0[:label]}): matched #{tier0[:assays].size} in-unit reference assays."
          return [ tier0[:assays], :same_unit_polygon, nil ]
        end
      end

      # Tier 0b: Upstream fluvial drainage basin (USGS NLDI / MERIT-Hydro) for mesoscale alluvial wild clays
      if category == "wild_clay" && @user_sample.respond_to?(:upstream_catchment) && @user_sample.upstream_catchment.present?
        cmeta = @user_sample.catchment_metadata.is_a?(Hash) ? @user_sample.catchment_metadata : {}
        area_sq_km = cmeta["area_sq_km"]&.to_f
        if area_sq_km && area_sq_km > MAX_CATCHMENT_AREA_SQ_KM
          @reasoning_log << format(
            "Tier 0b skipped: upstream drainage basin area (%.0f km²) exceeds %.0f km² mesoscale threshold; using local/regional spatial tiers.",
            area_sq_km, MAX_CATCHMENT_AREA_SQ_KM
          )
        else
          catchment_scope = polygon_spatial_scope(
            @user_sample.upstream_catchment,
            lat: lat,
            lng: lng,
            has_coords: has_coords,
            max_radius_meters: MAX_CATCHMENT_RADIUS_METERS
          )
          tier0b = match_filtered_in_scope(catchment_scope, filter_plan, min_count: MIN_POLYGON_MATCHES, category: category)
          if tier0b[:assays].size >= MIN_POLYGON_MATCHES
            basin_label = describe_catchment_source(cmeta)
            @reasoning_log << "Tier 0b hit (#{basin_label}, #{tier0b[:label]}): matched #{tier0b[:assays].size} upstream watershed assays."
            return [ tier0b[:assays], :upstream_catchment, nil ]
          end
        end
      end

      if has_coords
        # Tier 1: 15 km radius + lithology/category filter
        tier1 = match_filtered_in_scope(
          spatial_scope(lat, lng, LOCAL_RADIUS_METERS),
          filter_plan,
          min_count: MIN_SPATIAL_MATCHES,
          category: category
        )
        if tier1[:assays].size >= MIN_SPATIAL_MATCHES
          @reasoning_log << "Tier 1 hit (15 km radius, #{tier1[:label]}): matched #{tier1[:assays].size} local reference assays."
          return [ tier1[:assays], :local_15km, LOCAL_RADIUS_METERS ]
        else
          @reasoning_log << "Tier 1 fallback (15 km radius, #{tier1[:label]}): found #{tier1[:assays].size} assay(s) (minimum #{MIN_SPATIAL_MATCHES} required); expanding to 50 km."
        end

        # Tier 2: 50 km radius + lithology/category filter
        tier2 = match_filtered_in_scope(
          spatial_scope(lat, lng, REGIONAL_RADIUS_METERS),
          filter_plan,
          min_count: MIN_SPATIAL_MATCHES,
          category: category
        )
        if tier2[:assays].size >= MIN_SPATIAL_MATCHES
          @reasoning_log << "Tier 2 hit (50 km radius, #{tier2[:label]}): matched #{tier2[:assays].size} regional reference assays."
          return [ tier2[:assays], :regional_50km, REGIONAL_RADIUS_METERS ]
        else
          @reasoning_log << "Tier 2 fallback (50 km radius, #{tier2[:label]}): found #{tier2[:assays].size} assay(s) (minimum #{MIN_SPATIAL_MATCHES} required)."
        end

        # Tier 3: 50 km radius unfiltered (skipped for botanical wood_ash and mapped bedrock with known incompatible petrology)
        if category == "wood_ash"
          @reasoning_log << "Tier 3 skipped: unfiltered bedrock assays are chemically unrelated to 'wood_ash'; checking global category assays."
        elsif category == "crushed_rock" && filter_plan[:preferred_types].any?
          @reasoning_log << "Tier 3 skipped: preserving petrogenetic rock family (#{filter_plan[:preferred_types].first(3).join(', ')}) rather than pooling unrelated regional lithologies."
        else
          tier3 = valid_oxide_assays(spatial_scope(lat, lng, REGIONAL_RADIUS_METERS))
          if tier3.size >= MIN_SPATIAL_MATCHES
            @reasoning_log << "Tier 3 hit (50 km radius, unfiltered): matched #{tier3.size} regional assays across local rock types."
            return [ tier3, :regional_50km_unfiltered, REGIONAL_RADIUS_METERS ]
          else
            @reasoning_log << "Tier 3 fallback (50 km radius, unfiltered): found #{tier3.size} assay(s) (minimum #{MIN_SPATIAL_MATCHES} required); falling back to global lithology/category match."
          end
        end
      else
        @reasoning_log << "No valid GPS coordinates on sample; skipping spatial radius tiers (15 km / 50 km) and querying global reference assays."
      end

      # Tier 4: Global lithology/category-only query (bounded for large USGS/EarthChem tables)
      tier4 = match_filtered_in_scope(
        ReferenceAssay.publicly_visible.where("reference_assays.oxides <> '{}'::jsonb").order(id: :desc).limit(MAX_GLOBAL_ASSAYS),
        filter_plan,
        min_count: 1,
        category: category
      )
      if tier4[:assays].any?
        @reasoning_log << "Tier 4 hit (global lithology/category, #{tier4[:label]}): matched #{tier4[:assays].size} reference assay(s)."
        return [ tier4[:assays], :lithology_global, nil ]
      end

      # Tier 5: Built-in geological category defaults
      @reasoning_log << "Tier 5 fallback (category defaults): no matching reference assays found; using built-in '#{category}' baseline oxide profile."
      [ [], :category_default, nil ]
    end

    def describe_catchment_source(cmeta)
      comid = cmeta["comid"].to_s.strip.presence
      if cmeta["source"].to_s == "merit_hydro"
        comid ? "MERIT-Hydro upstream basin #{comid}" : "MERIT-Hydro upstream basin"
      else
        comid ? "USGS NLDI catchment COMID #{comid}" : "USGS NLDI upstream catchment"
      end
    end

    def polygon_spatial_scope(geometry, lat:, lng:, has_coords:, max_radius_meters: nil)
      scope = ReferenceAssay.publicly_visible.where("reference_assays.oxides <> '{}'::jsonb").within_polygon(geometry)
      if has_coords
        scope = scope.within_radius(lat, lng, max_radius_meters) if max_radius_meters
        scope = scope.with_distance_from(lat, lng).ordered_by_distance(lat, lng)
      end
      scope.limit(MAX_GLOBAL_ASSAYS)
    end

    def spatial_scope(lat, lng, radius_meters)
      ReferenceAssay
        .publicly_visible
        .where("reference_assays.oxides <> '{}'::jsonb")
        .within_radius(lat, lng, radius_meters)
        .with_distance_from(lat, lng)
        .ordered_by_distance(lat, lng)
        .limit(MAX_GLOBAL_ASSAYS)
    end

    def match_filtered_in_scope(scope, filter_plan, min_count:, category: nil)
      has_preferred = filter_plan[:preferred_types].any? || filter_plan[:substring_tokens].any?
      has_category = filter_plan[:category_types].any?
      has_lithology = filter_plan[:lithology_types].any?

      best = { assays: [], label: "unconstrained" }

      if has_preferred
        preferred_scope = apply_rock_type_filter(
          scope,
          exact_types: filter_plan[:preferred_types],
          substring_tokens: filter_plan[:substring_tokens]
        )
        preferred_assays = valid_oxide_assays(preferred_scope)
        label = describe_filter("lithology+category", filter_plan[:preferred_types], filter_plan[:substring_tokens])
        best = { assays: preferred_assays, label: label }
        return best if preferred_assays.size >= min_count

        # For crushed_rock with an explicit mapped lithology, only broaden within compatible
        # petrogenetic family (e.g. felsic granite -> felsic rocks, never pooling limestone or basalt).
        if category == "crushed_rock" && filter_plan[:preferred_types].any?
          family_types = compatible_petrogenetic_types(filter_plan[:preferred_types])
          if family_types.any? && (family_types - filter_plan[:preferred_types]).any?
            family_scope = apply_rock_type_filter(scope, exact_types: family_types, substring_tokens: [])
            family_assays = valid_oxide_assays(family_scope)
            if family_assays.size > best[:assays].size
              best = { assays: family_assays, label: describe_filter("petrogenetic-family", family_types, []) }
            end
          end
          return best
        end
      end

      if has_category
        category_scope = apply_rock_type_filter(
          scope,
          exact_types: filter_plan[:category_types],
          substring_tokens: []
        )
        category_assays = valid_oxide_assays(category_scope)
        label = describe_filter("category", filter_plan[:category_types], [])
        if category_assays.size >= best[:assays].size
          best = { assays: category_assays, label: label }
        end
        return best if category_assays.size >= min_count
      elsif has_lithology && !has_preferred
        lith_scope = apply_rock_type_filter(
          scope,
          exact_types: filter_plan[:lithology_types],
          substring_tokens: filter_plan[:substring_tokens]
        )
        lith_assays = valid_oxide_assays(lith_scope)
        label = describe_filter("lithology", filter_plan[:lithology_types], filter_plan[:substring_tokens])
        best = { assays: lith_assays, label: label }
      end

      best
    end

    def compatible_petrogenetic_types(preferred_types)
      down = preferred_types.map(&:downcase)
      PETROGENETIC_ROCK_FAMILIES.each_with_object([]) do |(_family, members), acc|
        acc.concat(members) if (members & down).any?
      end.uniq
    end

    def apply_rock_type_filter(scope, exact_types:, substring_tokens:)
      clauses = []
      binds = []

      if exact_types.any?
        clauses << "LOWER(reference_assays.rock_type) IN (?)"
        binds << exact_types.map(&:downcase)
      end

      substring_tokens.each do |token|
        sanitized = ActiveRecord::Base.sanitize_sql_like(token.downcase)
        clauses << "LOWER(reference_assays.rock_type) LIKE ?"
        binds << "%#{sanitized}%"
      end

      return scope.none if clauses.empty?

      scope.where(clauses.join(" OR "), *binds)
    end

    def describe_filter(kind, exact_types, substring_tokens)
      terms = (exact_types.first(4) + substring_tokens.first(3)).uniq
      terms.any? ? "#{kind}: #{terms.join(", ")}" : kind
    end

    def valid_oxide_assays(scope)
      fired_keys = CeramicOxides::KEYS - [ "LOI" ]
      scope.to_a.select do |assay|
        assay.oxides.is_a?(Hash) && fired_keys.any? { |k| assay.oxides[k].to_f.positive? }
      end
    end

    def build_assay_result(assays:, strategy:, search_radius:, category:, filter_plan:)
      oxide_ranges = {}
      preferred_types = Array(filter_plan[:preferred_types]).map(&:downcase)
      weights, declustered_cells, cell_weights = compute_declustered_weights(assays, preferred_types: preferred_types, category: category)

      measured_loi_pairs = []
      assays.each_with_index do |assay, idx|
        next if unmeasured_anhydrous_loi?(assay)

        measured_loi_pairs << [ [ assay.oxide_value("LOI") || 0.0, 0.0 ].max, weights[idx] ]
      end

      CeramicOxides::KEYS.each do |oxide|
        if oxide == "LOI" && measured_loi_pairs.any?
          raw_values = measured_loi_pairs.map(&:first)
          pairs = measured_loi_pairs
        else
          raw_values = assays.map { |assay| [ assay.oxide_value(oxide) || 0.0, 0.0 ].max }
          pairs = raw_values.zip(weights)
        end

        values = raw_values.sort
        min_v = values.first.round(RANGE_PRECISION)
        q1_v = percentile(values, 0.25).round(RANGE_PRECISION)
        median_v = percentile(values, 0.50).round(RANGE_PRECISION)
        q3_v = percentile(values, 0.75).round(RANGE_PRECISION)
        max_v = values.last.round(RANGE_PRECISION)
        iqr_v = (q3_v - q1_v).round(RANGE_PRECISION)

        weighted_med = weighted_percentile(pairs, 0.50)
        weighted_avg = weighted_mean(pairs)

        oxide_ranges[oxide] = {
          "min" => min_v,
          "q1" => q1_v,
          "median" => median_v,
          "q3" => q3_v,
          "max" => max_v,
          "iqr" => iqr_v,
          "weighted_median" => weighted_med.round(RANGE_PRECISION),
          "weighted_mean" => weighted_avg.round(RANGE_PRECISION)
        }
      end

      target_loi = oxide_ranges["LOI"]["weighted_median"].to_f
      raw_estimates = compute_coda_closed_oxides(assays, weights, target_loi)
      CeramicOxides::KEYS.each do |oxide|
        oxide_ranges[oxide]["coda_center"] = raw_estimates[oxide].round(RANGE_PRECISION)
      end

      n_kish = kish_effective_n(cell_weights)
      effective_n = (declustered_cells.positive? ? [ n_kish, declustered_cells.to_f ].min : n_kish).round(2)

      confidence = compute_confidence(
        strategy: strategy,
        sample_count: assays.size,
        assays: assays,
        cell_weights: cell_weights,
        unique_cells: declustered_cells,
        oxide_ranges: oxide_ranges
      )

      rock_summary = assays.map(&:rock_type).compact.tally.sort_by { |_, count| -count }.first(4)
                           .map { |rock, count| "#{rock} (#{count})" }.join(", ")
      weighting_summary = describe_weighting(assays, preferred_types, cell_weights, declustered_cells)
      @reasoning_log << "Computed CoDA log-ratio & quartile oxide baseline from #{assays.size} assay(s) [#{rock_summary}] using #{weighting_summary}; confidence=#{confidence}."

      apply_soil_profile_priors!(raw_estimates, oxide_ranges, category, effective_n: effective_n)
      normalized_oxides = normalize_to_exact_100(raw_estimates)
      CeramicOxides::KEYS.each do |oxide|
        oxide_ranges[oxide]["coda_center"] = normalized_oxides[oxide]
      end

      minor_oxides, trace_elements_ppm, rb_p50_ppm = propagate_minor_and_trace_chemistry(assays, weights)
      oxide_ranges["K2O"]["rb_p50_ppm"] = rb_p50_ppm if rb_p50_ppm&.positive?

      ranked_ids = assays.zip(weights).sort_by { |(_, w)| -w.to_f }.map { |(a, _)| a.id }

      Result.new(
        oxide_ranges: oxide_ranges,
        oxides: normalized_oxides,
        minor_oxides: minor_oxides,
        trace_elements_ppm: trace_elements_ppm,
        confidence_score: confidence,
        sample_count: assays.size,
        kish_n_eff: effective_n,
        unique_spatial_cells: declustered_cells,
        search_radius_meters: search_radius,
        strategy: strategy,
        reasoning_log: @reasoning_log,
        matched_assay_ids: ranked_ids
      )
    end

    def build_default_result(category)
      template = CATEGORY_DEFAULT_RANGES.fetch(category, CATEGORY_DEFAULT_RANGES["other"])
      oxide_ranges = template.transform_values(&:dup)
      raw_medians = oxide_ranges.transform_values { |stats| stats["median"] }
      apply_soil_profile_priors!(raw_medians, oxide_ranges, category)
      normalized_oxides = normalize_to_exact_100(raw_medians)
      CeramicOxides::KEYS.each do |oxide|
        oxide_ranges[oxide]["coda_center"] = normalized_oxides[oxide]
      end
      confidence = TIER_BASE_CONFIDENCE[:category_default]

      Result.new(
        oxide_ranges: oxide_ranges,
        oxides: normalized_oxides,
        minor_oxides: {},
        trace_elements_ppm: {},
        confidence_score: confidence,
        sample_count: 0,
        kish_n_eff: 0.0,
        unique_spatial_cells: 0,
        search_radius_meters: nil,
        strategy: :category_default,
        reasoning_log: @reasoning_log,
        matched_assay_ids: []
      )
    end

    def propagate_minor_and_trace_chemistry(assays, weights)
      return [ {}, {}, nil ] if assays.empty?

      normalized_minors = assays.map { |assay| normalize_numeric_hash(assay.minor_oxides) }
      normalized_traces = assays.map { |assay| normalize_numeric_hash(assay.trace_elements_ppm) }
      contributing_indices = {}

      minor_oxides = {}
      CeramicOxides::MINOR_KEYS.each do |oxide|
        down_key = oxide.downcase
        reporting = []
        assays.each_with_index do |assay, idx|
          val = normalized_minors[idx][down_key]
          next unless val

          reporting << [ val, weights[idx], assay, idx ]
        end
        next if reporting.empty?

        weighted_med = weighted_percentile(reporting.map { |v, w, _, _| [ v, w ] }, 0.50)
        coverage_ratio = reporting.size.to_f / assays.size
        has_authoritative = reporting.any? { |_, _, assay, _| AUTHORITATIVE_MINOR_SOURCES.include?(assay.source.to_s) }

        estimate =
          if coverage_ratio >= MINOR_OXIDE_FULL_COVERAGE_RATIO || has_authoritative
            weighted_med
          else
            scale = (coverage_ratio / MINOR_OXIDE_FULL_COVERAGE_RATIO).clamp(0.0, 1.0)
            weighted_med * scale
          end

        next if estimate < MINOR_OXIDE_MIN_WT_PCT

        minor_oxides[oxide] = estimate.round(MINOR_OXIDE_PRECISION)
        reporting.each { |_, _, _, idx| contributing_indices[idx] = true }
      end

      trace_elements_ppm = {}
      rb_p50_ppm = nil
      CeramicOxides::TRACE_ELEMENT_KEYS.each do |element|
        down_key = element.downcase
        reporting = []
        assays.each_with_index do |_, idx|
          val = normalized_traces[idx][down_key]
          next unless val

          reporting << [ val, weights[idx], idx ]
        end
        next if reporting.empty?

        pairs = reporting.map { |v, w, _| [ v, w ] }
        p75 = weighted_percentile(pairs, TRACE_ELEMENT_QUANTILE).round(TRACE_ELEMENT_PRECISION)
        next unless p75.positive?

        trace_elements_ppm[element] = p75
        rb_p50_ppm = weighted_percentile(pairs, 0.50).round(TRACE_ELEMENT_PRECISION) if element == "Rb"
        reporting.each { |_, _, idx| contributing_indices[idx] = true }
      end

      log_minor_and_trace_propagation(minor_oxides, trace_elements_ppm, contributing_indices.size, assays.size)
      [ minor_oxides, trace_elements_ppm, rb_p50_ppm ]
    end

    def log_minor_and_trace_propagation(minor_oxides, trace_elements_ppm, contributing_count, total_count)
      return if minor_oxides.empty? && trace_elements_ppm.empty?

      if minor_oxides.any? && trace_elements_ppm.any?
        @reasoning_log << "Propagated regional minor oxides (#{minor_oxides.keys.join(', ')}) and P75 trace elements (#{trace_elements_ppm.keys.join(', ')}) from #{contributing_count}/#{total_count} matched assays for hazard screening."
      elsif minor_oxides.any?
        @reasoning_log << "Propagated regional minor oxides (#{minor_oxides.keys.join(', ')}) from #{contributing_count}/#{total_count} matched assays for UMF & hazard screening."
      else
        @reasoning_log << "Propagated P75 trace elements (#{trace_elements_ppm.keys.join(', ')}) from #{contributing_count}/#{total_count} matched assays for hazard screening."
      end
    end

    def normalize_numeric_hash(hash)
      return {} unless hash.is_a?(Hash)

      hash.each_with_object({}) do |(k, v), acc|
        next if v.nil?

        num = Float(v)
        next if num.nan? || num.infinite? || !num.positive?

        acc[k.to_s.strip.downcase] = num
      rescue ArgumentError, TypeError
        next
      end
    end

    def unmeasured_anhydrous_loi?(assay)
      loi_val = assay.oxide_value("LOI").to_f
      return false if loi_val > 0.01

      meta = assay.raw_metadata.is_a?(Hash) ? assay.raw_metadata : {}
      return false unless meta["apparent_loi_pct"].nil?

      return true if ANHYDROUS_IGNEOUS_SOURCES.include?(assay.source.to_s)
      return true if meta["analysis_method"].to_s == "pxrf" && meta["measured_loi_pct"].nil?

      false
    end

    # Computes the Aitchison (1986) centered log-ratio (clr) weighted simplicial center
    # across the 10 non-volatile fired oxides using Martin-Fernandez et al. (2003)
    # multiplicative zero replacement, then closes to (100 - target_loi)% alongside target_loi.
    def compute_coda_closed_oxides(assays, weights, target_loi)
      fired_keys = CeramicOxides::KEYS - [ "LOI" ]
      clamped_loi = target_loi.to_f.clamp(0.0, 95.0)
      target_fired_sum = 100.0 - clamped_loi

      active_keys = fired_keys.select do |ox|
        assays.any? { |a| a.oxide_value(ox).to_f.positive? }
      end
      if active_keys.empty? || target_fired_sum <= 0.0
        return CeramicOxides::KEYS.index_with { |k| k == "LOI" ? clamped_loi : 0.0 }
      end

      total_w = weights.sum(&:to_f)
      norm_weights = total_w.positive? ? weights.map { |w| w.to_f / total_w } : Array.new(assays.size, 1.0 / assays.size)

      log_means = Hash.new(0.0)
      used_weight_sum = 0.0
      assays.each_with_index do |assay, idx|
        w = norm_weights[idx]
        next unless w.positive?

        row = active_keys.to_h { |ox| [ ox, [ assay.oxide_value(ox).to_f, 0.0 ].max ] }
        row_sum = row.values.sum
        next unless row_sum.positive?

        used_weight_sum += w
        # Normalize row onto 100% volatile-free subcomposition before zero replacement
        scaled = row.transform_values { |v| (v / row_sum) * 100.0 }
        zero_count = scaled.count { |_, v| v <= 0.0 }
        if zero_count.positive?
          min_pos = scaled.values.select(&:positive?).min || 1.0
          delta = [ CODA_ZERO_REPLACEMENT, 10.0 / zero_count, min_pos * 0.65 ].min
          scale_non_zero = [ 1.0 - ((zero_count * delta) / 100.0), 0.1 ].max
          scaled.each do |ox, v|
            scaled[ox] = v <= 0.0 ? delta : (v * scale_non_zero)
          end
        end

        scaled.each do |ox, v|
          log_means[ox] += w * Math.log(v)
        end
      end

      if used_weight_sum.positive? && (used_weight_sum - 1.0).abs > 1e-9
        log_means.transform_values! { |v| v / used_weight_sum }
      end

      geo = active_keys.to_h { |ox| [ ox, Math.exp(log_means[ox]) ] }
      geo_sum = geo.values.sum
      result = CeramicOxides::KEYS.index_with { 0.0 }
      if geo_sum.positive?
        active_keys.each do |ox|
          result[ox] = (geo[ox] / geo_sum) * target_fired_sum
        end
      end
      result["LOI"] = clamped_loi
      result
    end

    def compute_declustered_weights(assays, preferred_types:, category:)
      cmeta = @user_sample.respond_to?(:catchment_metadata) && @user_sample.catchment_metadata.is_a?(Hash) ? @user_sample.catchment_metadata : {}
      area_sq_km = cmeta["area_sq_km"]&.to_f
      catchment = if category == "wild_clay" && @user_sample.respond_to?(:upstream_catchment) &&
                     (area_sq_km.nil? || area_sq_km <= MAX_CATCHMENT_AREA_SQ_KM)
        @user_sample.upstream_catchment
      end

      raw_weights = assays.map { |assay| assay_weight(assay, preferred_types: preferred_types, catchment: catchment) }
      cell_members = Hash.new { |h, k| h[k] = [] }
      geo_cells = {}

      assays.each_with_index do |assay, idx|
        cell_key = if assay.latitude.present? && assay.longitude.present?
          lat_f = assay.latitude.to_f
          cos_lat = Math.cos(lat_f * Math::PI / 180.0).abs.clamp(0.05, 1.0)
          lng_step = CELL_DECLUSTER_DEG / cos_lat
          key = [ :geo, (lat_f / CELL_DECLUSTER_DEG).floor, (assay.longitude.to_f / lng_step).floor ]
          geo_cells[key] = true
          key
        else
          [ :unlocated, idx ]
        end
        cell_members[cell_key] << idx
      end

      weights = Array.new(assays.size, 0.0)
      cell_weights = []
      cell_members.each_value do |indices|
        w_max = indices.map { |i| raw_weights[i] }.max.to_f
        w_sum = indices.sum { |i| raw_weights[i].to_f }
        cell_weights << w_max
        indices.each do |i|
          weights[i] = w_sum.positive? ? (w_max * (raw_weights[i] / w_sum)) : (w_max / indices.size)
        end
      end

      unique_cell_count = geo_cells.any? ? geo_cells.size : cell_weights.size
      [ weights, unique_cell_count, cell_weights ]
    end

    def assay_weight(assay, preferred_types:, catchment: nil)
      source_w = source_weight_for(assay)
      lith_w = assay_matches_preferred?(assay, preferred_types) ? PREFERRED_LITHOLOGY_WEIGHT : 1.0
      dist_w = distance_weight_for(assay)
      catchment_w = catchment.present? && assay_in_polygon?(assay, catchment) ? UPSTREAM_CATCHMENT_WEIGHT : 1.0
      source_w * lith_w * dist_w * catchment_w
    end

    def source_weight_for(assay)
      src = assay.source.to_s
      if VERIFIED_LAB_SOURCES.include?(src)
        meta = assay.raw_metadata.is_a?(Hash) ? assay.raw_metadata : {}
        meta["analysis_method"].to_s == "pxrf" ? PXRF_SOURCE_WEIGHT : VERIFIED_SOURCE_WEIGHT
      elsif AUTHORITATIVE_LAB_DB_SOURCES.include?(src)
        AUTHORITATIVE_DB_SOURCE_WEIGHT
      else
        1.0
      end
    end

    def assay_in_polygon?(assay, polygon)
      return false unless polygon.present? && assay.latitude.present? && assay.longitude.present?

      pt = polygon.factory.point(assay.longitude.to_f, assay.latitude.to_f)
      polygon.covers?(pt) || polygon.intersects?(pt)
    rescue StandardError
      false
    end

    def assay_matches_preferred?(assay, preferred_types)
      return false if preferred_types.empty?

      preferred_types.include?(assay.rock_type.to_s.downcase)
    end

    def distance_weight_for(assay)
      return 1.0 unless assay.has_attribute?(:distance_meters)

      raw_meters = assay[:distance_meters]
      return 1.0 if raw_meters.nil?

      dist_km = [ raw_meters.to_f / 1000.0, 0.0 ].max
      effective_km = assay.fuzzed_coordinates? ? Math.hypot(dist_km, FUZZED_COORDINATE_UNCERTAINTY_KM) : dist_km
      1.0 / ((effective_km + IDW_SMOOTHING_KM)**IDW_POWER)
    end

    def describe_weighting(assays, preferred_types, cell_weights, unique_cells)
      parts = []
      has_distances = assays.any? { |a| a.has_attribute?(:distance_meters) && !a[:distance_meters].nil? }
      verified_count = assays.count { |a| VERIFIED_LAB_SOURCES.include?(a.source.to_s) }
      preferred_count = preferred_types.any? ? assays.count { |a| assay_matches_preferred?(a, preferred_types) } : 0
      n_eff = kish_effective_n(cell_weights).round(1)

      parts << "IDW spatial distance" if has_distances
      parts << "cell declustering (#{unique_cells} sites, n_eff=#{n_eff})" if unique_cells.positive? && unique_cells < assays.size
      parts << "lithology boost (#{preferred_count} preferred)" if preferred_count.positive?
      parts << "verified-lab boost (#{verified_count} at #{VERIFIED_SOURCE_WEIGHT}x)" if verified_count.positive?

      parts.any? ? "#{parts.join(" + ")} weighting" : "unweighted quartiles"
    end

    def apply_soil_profile_priors!(raw_estimates, oxide_ranges, category, effective_n: 0.0)
      return unless category == "wild_clay"

      profile = @user_sample.soil_profile
      return unless profile

      prior_scale = effective_n.to_f > 3.0 ? (6.0 / (3.0 + effective_n.to_f)).clamp(0.15, 1.0) : 1.0

      soil_source_label = case profile.source.to_s
      when "isric_soilgrids" then "ISRIC SoilGrids v2 horizon prior"
      when "csiro_slga" then "CSIRO SLGA soil prior"
      else "USDA SSURGO soil horizon prior"
      end
      clay_hz = profile.clay_rich_horizon

      # Bind carbonate & clay priors to the target clay-rich digging horizon (e.g. Bt)
      # rather than contaminating a non-calcareous Bt claypan with a deep 150 cm Ck caliche layer.
      caco3 = if clay_hz && clay_hz.key?("caco3_pct") && !clay_hz["caco3_pct"].nil?
        clay_hz["caco3_pct"].to_f
      else
        profile.max_caco3_pct.to_f
      end
      if caco3 >= SOIL_CACO3_THRESHOLD_PCT
        cao_base = [ caco3 * SOIL_CACO3_CAO_RATIO, SOIL_CACO3_MAX_CAO_BASE ].min
        max_loi_base = SOIL_CACO3_MAX_CAO_BASE * (SOIL_CACO3_LOI_RATIO / SOIL_CACO3_CAO_RATIO)
        loi_base = [ caco3 * SOIL_CACO3_LOI_RATIO, max_loi_base ].min
        delta_cao = (cao_base * SOIL_CACO3_CONSERVATIVE_SCALE * prior_scale).round(RANGE_PRECISION)
        delta_loi = (loi_base * SOIL_CACO3_CONSERVATIVE_SCALE * prior_scale).round(RANGE_PRECISION)

        raw_estimates["CaO"] = raw_estimates["CaO"].to_f + delta_cao
        raw_estimates["LOI"] = raw_estimates["LOI"].to_f + delta_loi
        nudge_oxide_range!(oxide_ranges, "CaO", delta_cao)
        nudge_oxide_range!(oxide_ranges, "LOI", delta_loi)

        @reasoning_log << format(
          "%s (%s): measured %.1f%% CaCO3 — nudged CaO (+%.2f%%) and LOI (+%.2f%%) toward carbonate-bearing soil prior.",
          soil_source_label, profile.summary_label, caco3, delta_cao, delta_loi
        )
      end

      clay_pct = clay_hz && clay_hz["clay_pct"].present? ? clay_hz["clay_pct"].to_f : profile.max_clay_pct.to_f
      if clay_pct >= SOIL_CLAY_THRESHOLD_PCT
        al_boost = (SOIL_CLAY_AL2O3_BOOST * prior_scale).round(RANGE_PRECISION)
        loi_boost = (SOIL_CLAY_LOI_BOOST * prior_scale).round(RANGE_PRECISION)
        raw_estimates["Al2O3"] = raw_estimates["Al2O3"].to_f + al_boost
        raw_estimates["LOI"] = raw_estimates["LOI"].to_f + loi_boost
        nudge_oxide_range!(oxide_ranges, "Al2O3", al_boost)
        nudge_oxide_range!(oxide_ranges, "LOI", loi_boost)

        hz_desc =
          if clay_hz
            depth = [ clay_hz["top_cm"], clay_hz["bottom_cm"] ].compact.join("–")
            depth.empty? ? "#{clay_hz["hzname"] || "B"} horizon" : "#{clay_hz["hzname"] || "B"} horizon (#{depth} cm)"
          else
            "B horizon"
          end
        pi_val = clay_hz && clay_hz["plasticity_index"].present? ? clay_hz["plasticity_index"].to_f : profile.max_plasticity_index&.to_f
        pi_desc = pi_val.present? ? ", Plasticity Index #{format("%.1f", pi_val)}" : ""

        @reasoning_log << format(
          "%s (%s): %s measured %.1f%% clay%s — gently reinforced clay aluminosilicate Al2O3 (+%.2f%%) and LOI (+%.2f%%).",
          soil_source_label, profile.summary_label, hz_desc, clay_pct, pi_desc, al_boost, loi_boost
        )
      end

      apply_taxminalogy_prior!(raw_estimates, oxide_ranges, profile, prior_scale: prior_scale)
    end

    def apply_taxminalogy_prior!(raw_estimates, oxide_ranges, profile, prior_scale: 1.0)
      return unless profile.respond_to?(:taxminalogy) && profile.taxminalogy.present?

      tax = profile.taxminalogy.to_s.downcase
      if tax.match?(/kaolinit|halloysit/)
        d_al = (1.2 * prior_scale).round(RANGE_PRECISION)
        d_loi = (0.8 * prior_scale).round(RANGE_PRECISION)
        raw_estimates["Al2O3"] = raw_estimates["Al2O3"].to_f + d_al
        raw_estimates["LOI"] = raw_estimates["LOI"].to_f + d_loi
        nudge_oxide_range!(oxide_ranges, "Al2O3", d_al)
        nudge_oxide_range!(oxide_ranges, "LOI", d_loi)
        @reasoning_log << format("USDA Soil Taxonomy mineralogy class '%s': reinforced 1:1 kaolinitic/halloysitic Al2O3 (+%.2f%%) and structural H2O+ LOI (+%.2f%%).", profile.taxminalogy, d_al, d_loi)
      elsif tax.match?(/smectit|montmorillonit|vermiculit/)
        d_si = (1.0 * prior_scale).round(RANGE_PRECISION)
        d_mg = (0.4 * prior_scale).round(RANGE_PRECISION)
        raw_estimates["SiO2"] = raw_estimates["SiO2"].to_f + d_si
        raw_estimates["MgO"] = raw_estimates["MgO"].to_f + d_mg
        nudge_oxide_range!(oxide_ranges, "SiO2", d_si)
        nudge_oxide_range!(oxide_ranges, "MgO", d_mg)
        @reasoning_log << format("USDA Soil Taxonomy mineralogy class '%s': reinforced 2:1 expandable smectitic SiO2 (+%.2f%%) and octahedral MgO (+%.2f%%).", profile.taxminalogy, d_si, d_mg)
      elsif tax.match?(/illit|micace/)
        d_k = (0.7 * prior_scale).round(RANGE_PRECISION)
        raw_estimates["K2O"] = raw_estimates["K2O"].to_f + d_k
        nudge_oxide_range!(oxide_ranges, "K2O", d_k)
        @reasoning_log << format("USDA Soil Taxonomy mineralogy class '%s': reinforced 2:1 illitic/micaceous interlayer K2O (+%.2f%%).", profile.taxminalogy, d_k)
      end
    end

    def nudge_oxide_range!(oxide_ranges, oxide, delta)
      range = oxide_ranges[oxide]
      return unless range && delta.nonzero?

      new_median = (range["median"].to_f + delta).clamp(0.0, 100.0).round(RANGE_PRECISION)
      range["median"] = new_median
      if range.key?("weighted_median")
        range["weighted_median"] = (range["weighted_median"].to_f + delta).clamp(0.0, 100.0).round(RANGE_PRECISION)
      end
      if range.key?("weighted_mean")
        range["weighted_mean"] = (range["weighted_mean"].to_f + delta).clamp(0.0, 100.0).round(RANGE_PRECISION)
      end
      if range.key?("coda_center")
        range["coda_center"] = (range["coda_center"].to_f + delta).clamp(0.0, 100.0).round(RANGE_PRECISION)
      end
      range["q3"] = [ range["q3"].to_f, new_median ].max.round(RANGE_PRECISION)
      range["max"] = [ range["max"].to_f, range["q3"] ].max.round(RANGE_PRECISION)
      range["q1"] = [ range["q1"].to_f, new_median ].min.round(RANGE_PRECISION)
      range["min"] = [ range["min"].to_f, range["q1"] ].min.round(RANGE_PRECISION)
      range["iqr"] = (range["q3"] - range["q1"]).round(RANGE_PRECISION)
    end

    def weighted_percentile(value_weight_pairs, quantile)
      return 0.0 if value_weight_pairs.empty?
      return value_weight_pairs.first.first.to_f if value_weight_pairs.length == 1

      sorted = value_weight_pairs.sort_by(&:first)
      weights = sorted.map { |_, w| w.to_f }
      total_weight = weights.sum
      return percentile(sorted.map(&:first), quantile) unless total_weight.positive?

      min_w, max_w = weights.minmax
      return percentile(sorted.map(&:first), quantile) if (max_w - min_w) <= 1e-12

      cumulative = 0.0
      cdf_points = sorted.map do |val, weight|
        midpoint = (cumulative + (0.5 * weight)) / total_weight
        cumulative += weight
        [ val.to_f, midpoint ]
      end

      q = quantile.to_f.clamp(0.0, 1.0)
      return cdf_points.first.first if q <= cdf_points.first.last
      return cdf_points.last.first if q >= cdf_points.last.last

      upper_idx = cdf_points.index { |_, p| p >= q }
      return cdf_points.last.first if upper_idx.nil?
      return cdf_points[upper_idx].first if upper_idx.zero?

      lower_val, lower_p = cdf_points[upper_idx - 1]
      upper_val, upper_p = cdf_points[upper_idx]
      span = upper_p - lower_p
      return upper_val unless span.positive?

      t = (q - lower_p) / span
      lower_val + ((upper_val - lower_val) * t)
    end

    def weighted_mean(value_weight_pairs)
      return 0.0 if value_weight_pairs.empty?

      total_weight = value_weight_pairs.sum { |_, w| w.to_f }
      return value_weight_pairs.sum { |v, _| v.to_f } / value_weight_pairs.length unless total_weight.positive?

      value_weight_pairs.sum { |v, w| v.to_f * w.to_f } / total_weight
    end

    def percentile(sorted, quantile)
      return 0.0 if sorted.empty?
      return sorted.first.to_f if sorted.length == 1

      rank = quantile.to_f * (sorted.length - 1)
      lower_idx = rank.floor
      upper_idx = rank.ceil
      weight = rank - lower_idx

      sorted[lower_idx].to_f + (sorted[upper_idx].to_f - sorted[lower_idx].to_f) * weight
    end

    def normalize_to_exact_100(raw_medians)
      normalized = CeramicOxides.normalize(raw_medians, precision: OXIDE_PRECISION)
      return CeramicOxides::KEYS.index_with { 0.0 } if normalized.nil?

      residual = (100.0 - normalized.values.sum).round(OXIDE_PRECISION)
      if residual != 0.0
        largest_key = normalized.max_by { |_, v| v }.first
        normalized[largest_key] = (normalized[largest_key] + residual).round(OXIDE_PRECISION)
      end

      normalized
    end

    def kish_effective_n(weights)
      return 0.0 if weights.empty?

      sum_w = weights.sum(&:to_f)
      sum_w2 = weights.sum { |w| w.to_f * w.to_f }
      return 0.0 unless sum_w.positive? && sum_w2.positive?

      (sum_w * sum_w) / sum_w2
    end

    def compute_confidence(strategy:, sample_count:, assays:, cell_weights:, unique_cells:, oxide_ranges:)
      base = TIER_BASE_CONFIDENCE.fetch(strategy, 0.15)
      return base.round(3) if strategy == :category_default || sample_count <= 0

      n_kish = kish_effective_n(cell_weights)
      effective_n = unique_cells.positive? ? [ n_kish, unique_cells.to_f ].min : n_kish
      count_bonus = 0.25 * (1.0 - Math.exp(-effective_n / 10.0))

      tightness_bonus =
        if effective_n >= 1.5
          total_iqr = oxide_ranges.values.sum { |stats| stats["iqr"].to_f }
          dispersion = (total_iqr / 30.0).clamp(0.0, 1.0)
          0.18 * (1.0 - dispersion)
        else
          0.0
        end

      distances_km = assays.filter_map do |a|
        a[:distance_meters].to_f / 1000.0 if a.has_attribute?(:distance_meters) && !a[:distance_meters].nil?
      end
      min_dist_km = distances_km.min
      dist_penalty = min_dist_km && min_dist_km > 15.0 ? [ (min_dist_km - 15.0) * 0.002, 0.08 ].min : 0.0

      (base + count_bonus + tightness_bonus - dist_penalty).clamp(0.05, 0.95).round(3)
    end
  end
end
