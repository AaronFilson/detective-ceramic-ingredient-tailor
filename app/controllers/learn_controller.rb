# frozen_string_literal: true

class LearnController < ApplicationController
  rate_limit to: 20, within: 5.minutes, only: %i[import_benchmark], with: -> {
    redirect_to learn_path, alert: "Too many benchmark import requests. Please wait a moment and try again."
  }

  def show
    @benchmarks = Chemistry::WorldCeramicBenchmarks.all
  end

  def import_benchmark
    bm = Chemistry::WorldCeramicBenchmarks.find(params[:key])
    return redirect_to learn_path, alert: "Unknown world ceramic benchmark." if bm.nil?

    minors = (bm.minor_oxides || {}).transform_keys(&:to_s)
    non_vol_minor = minors.slice(*Chemistry::UmfCalculator::MINOR_FIRED_OXIDES).values.sum(&:to_f)
    target_sum = non_vol_minor >= 0.5 ? (100.0 - non_vol_minor).clamp(10.0, 100.0) : 100.0
    normalized = CeramicOxides.normalize(bm.oxides, target_sum: target_sum)
    umf = Chemistry::UmfCalculator.call(normalized, minor_oxides: minors)
    qa = Chemistry::AnalyticalQaService.call(raw_oxides: bm.oxides, minor_oxides: minors)
    ref_assay = if bm.respond_to?(:reference_external_id) && bm.reference_external_id.present?
      ReferenceAssay.publicly_visible.find_by(external_id: bm.reference_external_id)
    end
    trace_ppm = ref_assay&.trace_elements_ppm.is_a?(Hash) ? ref_assay.trace_elements_ppm : {}

    sample = UserSample.new(
      title: "#{bm.name} (#{bm.country})",
      material_category: bm.material_category,
      latitude: bm.latitude,
      longitude: bm.longitude,
      notes: "#{bm.ceramic_tradition} — #{bm.geologic_setting}. #{bm.studio_firing_note} (#{bm.citation})"
    )
    assign_sample_ownership(sample)
    sample.geologic_unit = GeologicUnit.where(
      "boundary IS NOT NULL AND ST_Covers(ST_MakeValid(boundary), ST_SetSRID(ST_MakePoint(?, ?), 4326))",
      bm.longitude,
      bm.latitude
    ).first
    if sample.soil_pedology_applicable?
      sample.soil_profile = SoilProfile.within_radius(bm.latitude, bm.longitude, 250)
        .ordered_by_distance(bm.latitude, bm.longitude)
        .first
    end

    UserSample.transaction do
      sample.save!
      sample.assay_results.create!(
        source_type: :verified_lab_xrf,
        analysis_method: "xrf",
        lab_name: bm.survey_agency,
        lab_report_ref: bm.key.upcase,
        reference_assay: ref_assay,
        oxides: normalized,
        minor_oxides: minors,
        trace_elements_ppm: trace_ppm,
        umf_formula: umf,
        confidence_score: 0.96,
        promoted_to_reference: false,
        spatial_provenance: {
          "world_benchmark_key" => bm.key,
          "country" => bm.country,
          "raw_analytical_sum_pct" => qa.raw_sum_pct,
          "analytical_sum_qa" => qa.status.to_s
        },
        reasoning_log: [
          "Loaded published World Ceramic District benchmark: #{bm.name} (#{bm.region}, #{bm.country}).",
          "Geologic setting: #{bm.geologic_setting}.",
          "Studio firing note: #{bm.studio_firing_note}",
          "Source: #{bm.citation}."
        ]
      )
    end

    enqueue_benchmark_enrichment_jobs(sample)

    redirect_to sample_path(sample),
      notice: "Loaded #{bm.name} (#{bm.country}) into your studio workbench."
  end

  private

  def enqueue_benchmark_enrichment_jobs(sample)
    if defined?(SoilProfileLookupJob) && sample.soil_pedology_applicable? && sample.soil_profile_id.nil?
      SoilProfileLookupJob.perform_later(sample.id)
    end
    if defined?(FluvialCatchmentLookupJob) && defined?(Clients::UsgsNldiClient) && Clients::UsgsNldiClient.eligible_global_alluvial_sample?(sample)
      FluvialCatchmentLookupJob.perform_later(sample.id)
    end
    if defined?(MineralOccurrenceLookupJob) &&
        !MineralOccurrence.where(source: %w[usgs_mrds osm_overpass bc_minfile egdi_minerals4eu]).within_radius(sample.latitude, sample.longitude, 50_000).exists?
      MineralOccurrenceLookupJob.perform_later(sample.latitude, sample.longitude)
    end
  rescue StandardError => e
    Rails.logger.warn("[LearnController] Enrichment job enqueue skipped (#{e.class}): #{e.message}")
  end
end
