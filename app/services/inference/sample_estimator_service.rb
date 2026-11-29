# frozen_string_literal: true

module Inference
  class SampleEstimatorService
    # Heuristic estimates must remain strictly below verified lab assays (0.98).
    MAX_HEURISTIC_CONFIDENCE = 0.95

    FallbackBaseline = Struct.new(
      :oxides,
      :oxide_ranges,
      :minor_oxides,
      :trace_elements_ppm,
      :confidence_score,
      :reasoning_log,
      keyword_init: true
    )

    CATEGORY_DEFAULTS = {
      "wild_clay" => {
        "SiO2" => 59.5, "Al2O3" => 18.5, "Fe2O3" => 5.5, "CaO" => 2.2,
        "MgO" => 1.8, "Na2O" => 1.4, "K2O" => 2.6, "TiO2" => 0.8,
        "P2O5" => 0.1, "MnO" => 0.1, "LOI" => 7.5
      },
      "crushed_rock" => {
        "SiO2" => 58.0, "Al2O3" => 16.0, "Fe2O3" => 7.0, "CaO" => 6.0,
        "MgO" => 3.5, "Na2O" => 3.8, "K2O" => 2.5, "TiO2" => 1.1,
        "P2O5" => 0.3, "MnO" => 0.15, "LOI" => 1.65
      },
      "wood_ash" => {
        "SiO2" => 12.0, "Al2O3" => 2.5, "Fe2O3" => 1.2, "CaO" => 38.0,
        "MgO" => 6.0, "Na2O" => 1.3, "K2O" => 9.0, "TiO2" => 0.2,
        "P2O5" => 3.8, "MnO" => 1.0, "LOI" => 25.0
      },
      "other" => {
        "SiO2" => 60.0, "Al2O3" => 17.0, "Fe2O3" => 5.0, "CaO" => 3.0,
        "MgO" => 2.0, "Na2O" => 2.0, "K2O" => 2.5, "TiO2" => 0.8,
        "P2O5" => 0.2, "MnO" => 0.1, "LOI" => 7.4
      }
    }.freeze

    def self.call(user_sample, field_observation: nil, baseline_estimator: nil)
      new(
        user_sample,
        field_observation: field_observation,
        baseline_estimator: baseline_estimator
      ).call
    end

    def initialize(user_sample, field_observation: nil, baseline_estimator: nil)
      raise ArgumentError, "user_sample is required" if user_sample.nil?

      @user_sample = user_sample
      @field_observation = field_observation
      @baseline_estimator = baseline_estimator
    end

    def call
      baseline = resolve_baseline
      observation = @field_observation || @user_sample.latest_field_observation

      base_log = Array(baseline.reasoning_log).map(&:to_s)
      base_confidence = baseline.confidence_score.to_f
      final_minor_oxides = extract_baseline_numeric_hash(baseline, :minor_oxides)
      final_trace_elements = extract_baseline_numeric_hash(baseline, :trace_elements_ppm)

      if observation
        modified = Inference::ObservationModifierService.call(
          baseline.oxide_ranges,
          observation,
          material_category: @user_sample.material_category
        )
        final_oxides = modified.oxides
        final_ranges = modified.oxide_ranges
        final_umf = compute_umf(final_oxides, final_minor_oxides, fallback_umf: modified.umf_formula)
        combined_log = base_log + Array(modified.reasoning_log).map(&:to_s)
        final_confidence = (base_confidence + modified.confidence_adjustment.to_f).clamp(0.0, MAX_HEURISTIC_CONFIDENCE).round(3)
      else
        raw_oxides = baseline.oxides.is_a?(Hash) && !baseline.oxides.empty? ? baseline.oxides : extract_medians(baseline.oxide_ranges)
        final_oxides = Inference::ObservationModifierService.normalize_exact_oxides(raw_oxides.transform_keys(&:to_s))
        final_ranges = baseline.oxide_ranges || {}
        final_umf = compute_umf(final_oxides, final_minor_oxides)
        combined_log = base_log
        final_confidence = base_confidence.clamp(0.0, MAX_HEURISTIC_CONFIDENCE).round(3)
      end

      persist_assay_result(
        oxides: final_oxides,
        oxide_ranges: final_ranges,
        minor_oxides: final_minor_oxides,
        trace_elements_ppm: final_trace_elements,
        umf_formula: final_umf,
        confidence_score: final_confidence,
        reasoning_log: combined_log,
        spatial_provenance: extract_spatial_provenance(baseline)
      )
    end

    private

    def resolve_baseline
      estimator = if @baseline_estimator
        @baseline_estimator
      elsif defined?(Inference::BaselineEstimatorService)
        Inference::BaselineEstimatorService
      end

      return estimator.call(@user_sample) if estimator

      fallback_category_baseline
    end

    def persist_assay_result(attributes)
      assay_result = @user_sample.assay_results
        .spatial_heuristic_estimate
        .order(created_at: :desc, id: :desc)
        .first || @user_sample.assay_results.build(source_type: :spatial_heuristic_estimate)

      if attributes[:spatial_provenance].blank? && assay_result.persisted? && assay_result.spatial_provenance.present?
        attributes = attributes.except(:spatial_provenance)
      end

      assay_result.assign_attributes(attributes)
      assay_result.save!
      assay_result
    end

    def extract_medians(oxide_ranges)
      return {} unless oxide_ranges.is_a?(Hash)

      oxide_ranges.transform_keys(&:to_s).transform_values do |entry|
        if entry.is_a?(Hash)
          (entry["weighted_median"] || entry[:weighted_median] || entry["median"] || entry[:median] || 0.0).to_f
        else
          entry.to_f
        end
      end
    end

    def fallback_category_baseline
      category = @user_sample.material_category.to_s
      medians = CATEGORY_DEFAULTS.fetch(category, CATEGORY_DEFAULTS["other"])
      oxides = Inference::ObservationModifierService.normalize_exact_oxides(medians)

      ranges = oxides.transform_values do |med|
        spread = [ med * 0.25, 0.5 ].max
        r_min = [ med - spread, 0.0 ].max.round(2)
        r_max = [ med + spread, 100.0 ].min.round(2)
        r_q1  = ((r_min + med) / 2.0).round(2)
        r_q3  = ((med + r_max) / 2.0).round(2)
        {
          "min"    => r_min,
          "q1"     => r_q1,
          "median" => med,
          "q3"     => r_q3,
          "max"    => r_max,
          "iqr"    => (r_q3 - r_q1).round(2)
        }
      end

      FallbackBaseline.new(
        oxides: oxides,
        oxide_ranges: ranges,
        minor_oxides: {},
        trace_elements_ppm: {},
        confidence_score: 0.25,
        reasoning_log: [ "Applied default #{category.tr('_', ' ')} ceramic chemistry baseline (spatial estimator unavailable)." ]
      )
    end

    def extract_baseline_numeric_hash(baseline, attr_name)
      return {} unless baseline.respond_to?(attr_name)

      raw = baseline.public_send(attr_name)
      return {} unless raw.is_a?(Hash)

      raw.each_with_object({}) do |(k, v), acc|
        next if v.nil?

        num = Float(v)
        acc[k.to_s] = num if num.finite? && num.positive?
      rescue ArgumentError, TypeError
        next
      end
    end

    def compute_umf(final_oxides, final_minor_oxides, fallback_umf: nil)
      if final_minor_oxides.any?
        Chemistry::UmfCalculator.call(final_oxides, minor_oxides: final_minor_oxides)
      else
        fallback_umf || Chemistry::UmfCalculator.call(final_oxides)
      end
    end

    def extract_spatial_provenance(baseline)
      prov = {}
      prov["strategy"] = baseline.strategy.to_s if baseline.respond_to?(:strategy) && baseline.strategy.present?
      prov["sample_count"] = baseline.sample_count.to_i if baseline.respond_to?(:sample_count) && !baseline.sample_count.nil?
      prov["kish_n_eff"] = baseline.kish_n_eff.to_f.round(2) if baseline.respond_to?(:kish_n_eff) && !baseline.kish_n_eff.nil?
      prov["unique_spatial_cells"] = baseline.unique_spatial_cells.to_i if baseline.respond_to?(:unique_spatial_cells) && !baseline.unique_spatial_cells.nil?
      if baseline.respond_to?(:search_radius_meters) && baseline.search_radius_meters.present?
        prov["search_radius_meters"] = baseline.search_radius_meters.to_i
      end
      if baseline.respond_to?(:matched_assay_ids) && baseline.matched_assay_ids.present?
        prov["matched_assay_ids"] = Array(baseline.matched_assay_ids).first(50)
      end
      prov
    end
  end
end
