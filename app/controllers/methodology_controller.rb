# frozen_string_literal: true

require "csv"

class MethodologyController < ApplicationController
  rate_limit to: 20, within: 5.minutes, only: %i[import_crm], with: -> {
    redirect_to methodology_path, alert: "Too many CRM import requests. Please wait a moment and try again."
  }

  def show
    @crm_evaluations = Chemistry::CertifiedReferenceMaterials.evaluate_all
    @core_bibtex = Exporters::BibtexCitationSerializer.core_methodology_bibtex
  end

  def crm_benchmarks_csv
    evals = Chemistry::CertifiedReferenceMaterials.evaluate_all
    headers = %w[
      code name agency locality material_category raw_sum_pct qa_status
      SiO2 Al2O3 Fe2O3 CaO MgO Na2O K2O TiO2 P2O5 MnO LOI
      cia pia icv iugs_tas_volcanic irvine_baragar_series
      norm_mode norm_free_quartz_pct norm_rmsd_wt_pct
      umf_si_al_molar coe_ppm_per_c nbo_t_ox log10_eta_cone10_pa_s fragility_m optical_basicity_lambda
    ]

    csv_data = CSV.generate(headers: true) do |csv|
      csv << headers
      evals.each do |ev|
        c = ev.crm
        w = ev.weathering
        n = ev.normative
        csv << ([
          c.code, c.name, c.agency, c.locality, c.material_category,
          ev.qa_check.raw_sum_pct, ev.qa_check.status,
          *CeramicOxides::KEYS.map { |k| c.oxides[k].to_f.round(3) },
          w.cia, w.pia, w.icv,
          (c.material_category == "crushed_rock" && !c.mineral_separate ? w.tas_volcanic_name : nil),
          (c.material_category == "crushed_rock" && !c.mineral_separate ? w.tas_alkaline_series : nil),
          n&.mode, n&.free_quartz_pct, n&.rmsd_wt_pct,
          ev.umf_oxidation["si_al_ratio"], ev.coe_report.coe,
          ev.melt_oxidation.nbo_t, ev.melt_oxidation.cone_viscosities&.dig("10"),
          ev.melt_oxidation.fragility_m,
          ev.melt_oxidation.optical_basicity
        ])
      end
    end

    send_data csv_data,
      type: "text/csv; charset=utf-8",
      disposition: 'attachment; filename="dci-tailor-usgs-nist-crm-benchmarks.csv"'
  end

  def import_crm
    crm = Chemistry::CertifiedReferenceMaterials.find(params[:key])
    return redirect_to methodology_path, alert: "Unknown Certified Reference Material." if crm.nil?

    ev = Chemistry::CertifiedReferenceMaterials.evaluate(crm)
    sample = UserSample.new(
      title: "#{crm.code} — #{crm.name}",
      material_category: crm.material_category,
      latitude: crm.latitude,
      longitude: crm.longitude,
      notes: "Certified Reference Material (#{crm.locality}). #{crm.citation}. #{crm.petrological_note}"
    )
    assign_sample_ownership(sample)
    sample.geologic_unit = GeologicUnit.where(
      "boundary IS NOT NULL AND ST_Covers(ST_MakeValid(boundary), ST_SetSRID(ST_MakePoint(?, ?), 4326))",
      crm.longitude,
      crm.latitude
    ).first
    if sample.soil_pedology_applicable? && crm.latitude.present? && crm.longitude.present?
      sample.soil_profile = SoilProfile.within_radius(crm.latitude, crm.longitude, 500).first
    end

    UserSample.transaction do
      sample.save!
      sample.assay_results.create!(
        source_type: :verified_lab_xrf,
        lab_name: "#{crm.agency} Certified Reference Material",
        lab_report_ref: crm.code,
        oxides: ev.normalized_oxides,
        minor_oxides: crm.minor_oxides,
        trace_elements_ppm: crm.trace_elements_ppm,
        umf_formula: ev.umf_oxidation,
        confidence_score: 0.99,
        promoted_to_reference: false,
        spatial_provenance: {
          "crm_key" => crm.key,
          "raw_analytical_sum_pct" => ev.qa_check.raw_sum_pct,
          "analytical_sum_qa" => ev.qa_check.status.to_s
        },
        reasoning_log: [
          "Loaded official #{crm.code} (#{crm.name}) Certificate of Analysis (raw analytical sum #{format('%.2f', ev.qa_check.raw_sum_pct)} wt%) — normalized to 100.00% wt basis.",
          "Citation: #{crm.citation} (#{crm.doi_or_url}).",
          crm.petrological_note
        ]
      )
    end

    begin
      if sample.soil_pedology_applicable? && sample.soil_profile_id.nil? && crm.latitude.present? && crm.longitude.present?
        SoilProfileLookupJob.perform_later(sample.id)
      end
      if crm.latitude.present? && crm.longitude.present?
        MineralOccurrenceLookupJob.perform_later(crm.latitude, crm.longitude)
      end
    rescue StandardError
      nil
    end

    redirect_to sample_path(sample),
      notice: "Loaded #{crm.code} (#{crm.name}) into your studio workbench."
  end
end
