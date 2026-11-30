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

    normalized = CeramicOxides.normalize(bm.oxides)
    umf = Chemistry::UmfCalculator.call(normalized, minor_oxides: bm.minor_oxides)
    qa = Chemistry::AnalyticalQaService.call(raw_oxides: bm.oxides, minor_oxides: bm.minor_oxides)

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

    UserSample.transaction do
      sample.save!
      sample.assay_results.create!(
        source_type: :verified_lab_xrf,
        lab_name: bm.survey_agency,
        lab_report_ref: bm.key.upcase,
        oxides: normalized,
        minor_oxides: bm.minor_oxides,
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

    redirect_to sample_path(sample),
      notice: "Loaded #{bm.name} (#{bm.country}) into your studio workbench."
  end
end
