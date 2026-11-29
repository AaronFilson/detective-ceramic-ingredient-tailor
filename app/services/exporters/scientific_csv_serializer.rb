# frozen_string_literal: true

require "csv"

module Exporters
  # Serializes one or more evaluated geochemical samples into a tidy wide UTF-8 CSV
  # suitable for R (compositions / GCDkit), Python (pyrolite / pandas), or Excel.
  class ScientificCsvSerializer
    HEADERS = (
      %w[
        sample_id title material_category latitude longitude
        macrostrat_id geologic_unit age_bounds_ma
        assay_source_type analysis_method score raw_analytical_sum_pct
      ] +
      CeramicOxides::KEYS.map { |k| "#{k}_wt_pct" } +
      %w[
        cia pia icv wip iugs_tas_volcanic iugs_tas_plutonic irvine_baragar_series
        norm_mode norm_free_quartz_pct norm_phyllosilicates_pct norm_feldspars_pct norm_carbonates_pct norm_rmsd_wt_pct
        umf_r2o umf_ro umf_al2o3 umf_sio2 umf_si_al_molar coe_ppm_per_c
        nbo_t_ox nbo_t_red log10_eta_cone6_pa_s log10_eta_cone10_pa_s fragility_m optical_basicity_lambda
      ]
    ).freeze

    def self.call(sample_or_assay)
      assay = sample_or_assay.is_a?(AssayResult) ? sample_or_assay : sample_or_assay&.latest_assay_result
      sample = sample_or_assay.is_a?(AssayResult) ? sample_or_assay.user_sample : sample_or_assay
      raise ArgumentError, "UserSample and AssayResult are required" if sample.nil? || assay.nil?

      majors = (assay.oxides || {}).transform_keys(&:to_s)
      raise ArgumentError, "AssayResult has no oxide values" if majors.values.all? { |v| v.to_f <= 0.0 }

      minors = (assay.minor_oxides || {}).transform_keys(&:to_s)
      w = Chemistry::WeatheringIndicesService.call(majors)
      latest_obs = sample.respond_to?(:latest_field_observation) ? sample.latest_field_observation : nil
      soil_hz_caco3 = sample.soil_profile&.clay_rich_horizon&.dig("caco3_pct")
      confirmed_carbonate_free = latest_obs&.vinegar_fizz == "none" ||
        (latest_obs&.vinegar_fizz.blank? && !soil_hz_caco3.nil? && soil_hz_caco3.to_f <= 0.0)
      norm = Chemistry::NormativeMineralogyService.call(
        majors,
        material_category: sample.material_category,
        carbonate_free: confirmed_carbonate_free
      )
      umf = assay.umf_formula.presence || Chemistry::UmfCalculator.call(majors, minor_oxides: minors)
      coe = Chemistry::CoeCalculator.call(umf, oxides: majors, minor_oxides: minors)
      melt_ox = Chemistry::MeltPhysicsService.call(majors, minor_oxides: minors, atmosphere: "oxidation")
      melt_red = Chemistry::MeltPhysicsService.call(majors, minor_oxides: minors, atmosphere: "reduction")
      unit = sample.geologic_unit

      CSV.generate(headers: true) do |csv|
        csv << HEADERS
        csv << (
          [
            sample.id,
            sample.title,
            sample.material_category,
            sample.latitude&.round(6),
            sample.longitude&.round(6),
            unit&.macrostrat_id,
            unit&.name || unit&.strat_name,
            unit&.chronostratigraphic_age_bounds,
            assay.source_type,
            assay.analysis_method,
            assay.confidence_score&.to_f,
            assay.raw_analytical_sum_pct
          ] +
          CeramicOxides::KEYS.map { |k| majors[k].to_f.round(2) } +
          [
            w&.cia,
            w&.pia,
            w&.icv,
            w&.wip,
            (sample.crushed_rock? ? w&.tas_volcanic_name : nil),
            (sample.crushed_rock? ? w&.tas_plutonic_name : nil),
            (sample.crushed_rock? ? w&.tas_alkaline_series : nil),
            norm&.mode,
            norm&.free_quartz_pct,
            norm&.total_phyllosilicates_pct,
            norm&.total_feldspars_pct,
            norm&.total_carbonates_pct,
            norm&.rmsd_wt_pct,
            umf["r2o_total"],
            umf["ro_total"],
            umf.dig("intermediates", "Al2O3"),
            umf.dig("glass_formers", "SiO2"),
            umf["si_al_ratio"],
            coe.coe,
            melt_ox.nbo_t,
            melt_red.nbo_t,
            melt_ox.cone_viscosities&.dig("6"),
            melt_ox.cone_viscosities&.dig("10"),
            melt_ox.fragility_m,
            melt_ox.optical_basicity
          ]
        )
      end
    end
  end
end
