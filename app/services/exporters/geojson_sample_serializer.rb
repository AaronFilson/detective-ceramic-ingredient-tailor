# frozen_string_literal: true

module Exporters
  # Serializes a UserSample + AssayResult into a strict RFC 7946 GeoJSON Feature
  # containing WGS84 [longitude, latitude] geometry, normalized whole-rock oxides,
  # minor oxides, trace elements (ppm), empirical quartile ranges, silicate weathering
  # & IUGS TAS indices, NNLS normative mineralogy, Seger UMF (oxidation & reduction),
  # linear thermal expansion (COE), silicate melt physics (NBO/T, Giordano 2008 VFT
  # viscosity, optical basicity), and full geological/pedological/specimen provenance.
  class GeojsonSampleSerializer
    SCHEMA_VERSION = "1.0.0"

    def self.call(sample_or_assay)
      new(sample_or_assay).call
    end

    def initialize(sample_or_assay)
      if sample_or_assay.is_a?(AssayResult)
        @assay_result = sample_or_assay
        @sample = sample_or_assay.user_sample
      elsif sample_or_assay.is_a?(UserSample)
        @sample = sample_or_assay
        @assay_result = sample_or_assay.latest_assay_result
      else
        raise ArgumentError, "Expected UserSample or AssayResult, got #{sample_or_assay.class}"
      end

      raise ArgumentError, "UserSample is required" if @sample.nil?
      raise ArgumentError, "AssayResult is required" if @assay_result.nil?
    end

    def call
      majors = (@assay_result.oxides || {}).transform_keys(&:to_s)
      raise ArgumentError, "AssayResult has no oxide values" if majors.values.all? { |v| v.to_f <= 0.0 }

      minors = (@assay_result.minor_oxides || {}).transform_keys(&:to_s).select { |_, v| v.to_f.positive? }
      traces = (@assay_result.trace_elements_ppm || {}).transform_keys(&:to_s).select { |_, v| v.to_f.positive? }

      weathering = Chemistry::WeatheringIndicesService.call(majors)
      latest_obs = @sample.respond_to?(:latest_field_observation) ? @sample.latest_field_observation : nil
      soil_hz_caco3 = @sample.soil_profile&.clay_rich_horizon&.dig("caco3_pct")
      confirmed_carbonate_free = latest_obs&.vinegar_fizz == "none" ||
        (latest_obs&.vinegar_fizz.blank? && !soil_hz_caco3.nil? && soil_hz_caco3.to_f <= 0.0)
      normative = Chemistry::NormativeMineralogyService.call(
        majors,
        material_category: @sample.material_category,
        carbonate_free: confirmed_carbonate_free
      )
      umf_ox = @assay_result.umf_formula.presence || Chemistry::UmfCalculator.call(majors, minor_oxides: minors)
      umf_red = Chemistry::UmfCalculator.call(majors, minor_oxides: minors, atmosphere: "reduction")
      coe = Chemistry::CoeCalculator.call(umf_ox, oxides: majors, minor_oxides: minors)
      melt_ox = Chemistry::MeltPhysicsService.call(majors, minor_oxides: minors, atmosphere: "oxidation")
      melt_red = Chemistry::MeltPhysicsService.call(majors, minor_oxides: minors, atmosphere: "reduction")

      lat = @sample.latitude&.to_f
      lng = @sample.longitude&.to_f
      has_coords = !lat.nil? && !lng.nil?

      feature = {
        "type" => "Feature",
        "id" => "dci-sample-#{@sample.id}"
      }
      if has_coords
        lon6 = lng.round(6)
        lat6 = lat.round(6)
        feature["bbox"] = [ lon6, lat6, lon6, lat6 ]
        feature["geometry"] = {
          "type" => "Point",
          "coordinates" => [ lon6, lat6 ]
        }
      else
        feature["geometry"] = nil
      end

      feature["properties"] = {
        "schema" => "dci-tailor.geochemical-sample.geojson",
        "schema_version" => SCHEMA_VERSION,
        "exported_at" => Time.current.utc.iso8601,
        "sample" => {
          "id" => @sample.id,
          "title" => @sample.title,
          "material_category" => @sample.material_category,
          "notes" => @sample.notes,
          "created_at" => @sample.created_at&.utc&.iso8601
        },
        "assay" => {
          "id" => @assay_result.id,
          "source_type" => @assay_result.source_type,
          "analysis_method" => @assay_result.analysis_method,
          "lab_name" => @assay_result.lab_name,
          "lab_report_ref" => @assay_result.lab_report_ref,
          "score_type" => @assay_result.verified_lab? ? "analytical_confidence" : "heuristic_calibration_index",
          "score" => @assay_result.confidence_score&.to_f,
          "raw_analytical_sum_pct" => @assay_result.raw_analytical_sum_pct,
          "analytical_sum_qa_status" => @assay_result.analytical_sum_qa
        }.compact,
        "oxides_wt_pct" => CeramicOxides::KEYS.index_with { |k| majors[k].to_f.round(2) },
        "minor_oxides_wt_pct" => minors.transform_values { |v| v.to_f.round(4) },
        "trace_elements_ppm" => traces.transform_values { |v| v.to_f.round(2) },
        "oxide_uncertainty_ranges" => @assay_result.oxide_ranges || {},
        "weathering_and_petrology" => serialize_weathering(weathering),
        "normative_mineralogy" => serialize_normative(normative),
        "ceramic_thermochemistry" => {
          "umf_oxidation" => umf_ox,
          "umf_reduction_cone10" => umf_red,
          "coe_linear_ppm_per_c" => coe.coe,
          "coe_fit_classification" => coe.risk_label,
          "melt_physics_oxidation" => serialize_melt(melt_ox),
          "melt_physics_reduction" => serialize_melt(melt_red)
        },
        "provenance" => serialize_provenance
      }

      feature
    end

    private

    def serialize_weathering(w)
      return nil unless w

      {
        "cia_nesbitt_young_1982" => w.cia,
        "pia_fedo_1995" => w.pia,
        "icv_cox_1995" => w.icv,
        "wip_parker_1970" => w.wip,
        "carbonate_cao_star_capped" => w.carbonate_capped,
        "a_cn_k_molar_pct" => w.a_cn_k,
        "weathering_regime" => w.weathering_regime,
        "tas_applicable_igneous" => @sample.crushed_rock?,
        "tas_anhydrous_sio2_wt_pct" => w.tas_sio2,
        "tas_anhydrous_alkalis_wt_pct" => w.tas_alkalis,
        "iugs_tas_volcanic" => (@sample.crushed_rock? ? w.tas_volcanic_name : nil),
        "iugs_tas_plutonic" => (@sample.crushed_rock? ? w.tas_plutonic_name : nil),
        "irvine_baragar_1971_series" => (@sample.crushed_rock? ? w.tas_alkaline_series : nil)
      }
    end

    def serialize_normative(n)
      return nil unless n

      {
        "mode" => n.mode.to_s,
        "mode_label" => n.mode_label,
        "rmsd_wt_pct" => n.rmsd_wt_pct,
        "free_quartz_pct" => n.free_quartz_pct,
        "total_phyllosilicates_pct" => n.total_phyllosilicates_pct,
        "total_feldspars_pct" => n.total_feldspars_pct,
        "total_carbonates_pct" => n.total_carbonates_pct,
        "dunting_risk_573c" => n.dunting_risk.to_s,
        "minerals" => n.minerals.map { |m| m.transform_keys(&:to_s).merge("group" => m[:group].to_s) }
      }
    end

    def serialize_melt(mp)
      return nil unless mp

      {
        "atmosphere" => mp.atmosphere,
        "nbo_t" => mp.nbo_t,
        "asi" => mp.asi,
        "peraluminous" => mp.peraluminous,
        "polymerization_label" => mp.polymerization_label,
        "grd08_applicable" => mp.grd_applicable,
        "log10_eta_pa_s_cones" => mp.cone_viscosities,
        "tg_celsius" => mp.tg_celsius,
        "angell_fragility_m" => mp.fragility_m,
        "fragility_regime" => mp.fragility_label,
        "optical_basicity_lambda" => mp.optical_basicity
      }
    end

    def serialize_provenance
      unit = @sample.geologic_unit
      soil = @sample.soil_profile
      matched = @assay_result.matched_reference_assays(limit: 25)

      {
        "geologic_unit" => unit && {
          "macrostrat_id" => unit.macrostrat_id,
          "name" => unit.name,
          "strat_name" => unit.strat_name,
          "age" => unit.age,
          "age_bounds_ma" => unit.chronostratigraphic_age_bounds,
          "map_scale" => unit.map_scale,
          "source_id" => unit.source_id,
          "primary_reference" => unit.primary_reference_summary,
          "macrostrat_url" => unit.macrostrat_sift_url
        }.compact,
        "soil_profile" => soil && {
          "source" => soil.source,
          "mukey" => soil.mukey,
          "component_name" => soil.component_name,
          "map_unit_name" => soil.map_unit_name,
          "taxminalogy" => soil.taxminalogy,
          "parent_material_kind" => soil.parent_material_kind
        }.compact,
        "upstream_catchment" => (@sample.catchment_metadata.presence if @sample.respond_to?(:catchment_metadata)),
        "spatial_estimation" => @assay_result.spatial_provenance.presence,
        "contributing_specimens" => matched.map do |ref|
          {
            "id" => ref.id,
            "source" => ref.source,
            "external_id" => ref.fuzzed_coordinates? ? nil : ref.external_id,
            "rock_type" => ref.rock_type,
            "igsn" => ref.fuzzed_coordinates? ? nil : ref.igsn,
            "doi" => ref.doi,
            "analytical_method" => ref.analytical_method_label
          }.compact
        end,
        "reasoning_log" => Array(@assay_result.reasoning_log)
      }.compact
    end
  end
end
