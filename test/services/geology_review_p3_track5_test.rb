# frozen_string_literal: true

require "test_helper"

class GeologyReviewP3Track5Test < ActionDispatch::IntegrationTest
  include SamplesHelper
  include PetrologyChartsHelper

  setup do
    StudioSetting.current.complete_onboarding!(studio_name: "PhD Petrology Review Suite", default_fired_cone: "10")
  end

  test "Adversarial Edge Cases 1-5: Irvine-Baragar 1971 6th-order polynomial, carbonate/ultramafic/quartzite guards, 3-branch CIPW, reduction COE, and Winkler polygon" do
    # 1. Exact Irvine & Baragar (1971) 6th-order curve classifies USGS BCR-2, AGV-2, and RGM-2 as Subalkaline
    bcr2 = Chemistry::CertifiedReferenceMaterials.evaluate("usgs_bcr_2")
    agv2 = Chemistry::CertifiedReferenceMaterials.evaluate("usgs_agv_2")
    rgm2 = Chemistry::CertifiedReferenceMaterials.evaluate("usgs_rgm_2")

    assert_equal "Basaltic Andesite", bcr2.weathering.tas_volcanic_name
    assert_equal "Subalkaline", bcr2.weathering.tas_alkaline_series
    assert_equal "Trachyandesite", agv2.weathering.tas_volcanic_name
    assert_equal "Subalkaline", agv2.weathering.tas_alkaline_series
    assert_equal "Rhyolite", rgm2.weathering.tas_volcanic_name
    assert_equal "Subalkaline", rgm2.weathering.tas_alkaline_series

    # 2. Pure calcitic limestone and botanical wood ash suppress silicate CIA and igneous TAS
    limestone = Chemistry::WeatheringIndicesService.call(
      "SiO2" => 2.5, "Al2O3" => 0.6, "Fe2O3" => 0.3, "CaO" => 54.0,
      "MgO" => 0.8, "Na2O" => 0.05, "K2O" => 0.1, "LOI" => 41.65
    )
    assert_nil limestone.cia
    assert_nil limestone.tas_volcanic_name

    # Low-Al2O3 ultramafic serpentinite suppresses silicate CIA
    serpentinite = Chemistry::WeatheringIndicesService.call(
      "SiO2" => 40.5, "Al2O3" => 1.2, "Fe2O3" => 8.0, "CaO" => 0.5,
      "MgO" => 37.5, "Na2O" => 0.05, "K2O" => 0.02, "LOI" => 12.23
    )
    assert_nil serpentinite.cia

    # Ultra-siliceous orthoquartzite (>85% volatile-free SiO2) gets explicit silica label rather than nil
    quartzite = Chemistry::WeatheringIndicesService.call(
      "SiO2" => 94.5, "Al2O3" => 2.8, "Fe2O3" => 0.6, "CaO" => 0.2,
      "MgO" => 0.1, "Na2O" => 0.2, "K2O" => 0.8, "LOI" => 0.8
    )
    assert_includes quartzite.tas_volcanic_name, "Ultra-Siliceous"

    # 3. 3-branch CIPW norm prevents Nepheline + Hypersthene coexistence and supports Corundum on peraluminous granite
    basanite_norm = Chemistry::NormativeMineralogyService.call(
      {
        "SiO2" => 43.0, "Al2O3" => 15.5, "Fe2O3" => 11.5, "CaO" => 10.2,
        "MgO" => 8.5, "Na2O" => 5.8, "K2O" => 2.4, "TiO2" => 2.2,
        "P2O5" => 0.5, "MnO" => 0.2, "LOI" => 0.2
      },
      material_category: "crushed_rock"
    )
    assert_equal :cipw_igneous, basanite_norm.mode
    mineral_keys = basanite_norm.minerals.map { |m| m[:key] }
    assert_includes mineral_keys, "nepheline"
    assert_not_includes mineral_keys, "hypersthene"
    assert_not_includes mineral_keys, "quartz"

    peraluminous_norm = Chemistry::NormativeMineralogyService.call(
      {
        "SiO2" => 73.0, "Al2O3" => 16.5, "Fe2O3" => 1.2, "CaO" => 0.5,
        "MgO" => 0.3, "Na2O" => 3.1, "K2O" => 4.5, "TiO2" => 0.15,
        "P2O5" => 0.25, "MnO" => 0.05, "LOI" => 0.45
      },
      material_category: "crushed_rock"
    )
    assert_includes peraluminous_norm.minerals.map { |m| m[:key] }, "corundum"

    # Confirmed carbonate-free clay suppresses normative Calcite/Dolomite
    clay_ox = {
      "SiO2" => 56.0, "Al2O3" => 19.0, "Fe2O3" => 6.0, "CaO" => 2.8,
      "MgO" => 2.2, "Na2O" => 1.1, "K2O" => 2.4, "TiO2" => 0.8, "LOI" => 9.7
    }
    norm_no_fizz = Chemistry::NormativeMineralogyService.call(clay_ox, material_category: "wild_clay", carbonate_free: true)
    assert_equal 0.0, norm_no_fizz.total_carbonates_pct

    # 4. Reduction UMF retains divalent FeO mass and expansion in CoeCalculator
    fe_rich = {
      "SiO2" => 52.0, "Al2O3" => 15.0, "Fe2O3" => 13.0, "CaO" => 8.0,
      "MgO" => 5.0, "Na2O" => 2.5, "K2O" => 1.5, "TiO2" => 1.8, "LOI" => 1.2
    }
    red_umf = Chemistry::UmfCalculator.call(fe_rich, atmosphere: "reduction")
    red_coe = Chemistry::CoeCalculator.call(red_umf)
    feo_driver = red_coe.top_contributors.find { |c| c[:oxide] == "FeO" }
    assert_not_nil feo_driver
    assert_operator feo_driver[:contribution], :>, 0.8

    # 5. Winkler (1954) exact polygon membership does NOT mislabel silty loess (18% clay, 72% silt, 10% sand) as Zone I
    loess_soil = SoilProfile.new(
      source: "usda_ssurgo",
      mukey: "loess-1",
      horizons: [ { "hzname" => "Bw", "clay_pct" => 18.0, "silt_pct" => 72.0, "sand_pct" => 10.0 } ]
    )
    winkler = winkler_texture_ternary_svg_data(loess_soil)
    assert_includes winkler[:assessment], "Silty / Short Loessic Body"
    assert_not_includes winkler[:assessment], "Zone I —"
  end

  test "Adversarial Edge Cases 6-11: short_non_plastic rock/ash guard, pedogenic horizon combinations, and Spatial Atlas underscore search" do
    ranges = CeramicOxides::KEYS.index_with do |k|
      v = k == "SiO2" ? 70.0 : (k == "Al2O3" ? 15.0 : 1.5)
      { "min" => v - 1.0, "q1" => v - 0.5, "median" => v, "weighted_median" => v, "q3" => v + 0.5, "max" => v + 1.0 }
    end

    rock_sample = UserSample.new(title: "Crushed Pegmatite", material_category: :crushed_rock)
    rock_obs = rock_sample.field_observations.build(plasticity: :short_non_plastic)
    mod_res = Inference::ObservationModifierService.call(ranges, rock_obs)
    assert mod_res.reasoning_log.any? { |l| l.include?("without altering primary silicate chemistry") }
    assert_not mod_res.reasoning_log.any? { |l| l.include?("kaolinite") }

    assert_includes decode_pedogenic_horizon("Bt/E"), "Combination B/E"
    assert_includes decode_pedogenic_horizon("Bt/E"), "argillic"
    assert_includes decode_pedogenic_horizon("3Bt1"), "3rd parent material"
    assert_includes decode_pedogenic_horizon("Oie"), "fibric"
    assert_includes decode_pedogenic_horizon("Bqm"), "secondary silica cementation"

    ReferenceAssay.create!(
      source: "usgs_ngdb",
      external_id: "ATLAS-GLACIAL-1",
      rock_type: "glacial_clay",
      latitude: 47.62,
      longitude: -122.34,
      oxides: { "SiO2" => 60.0, "Al2O3" => 17.5, "Fe2O3" => 6.0, "CaO" => 3.0, "MgO" => 2.0, "Na2O" => 2.0, "K2O" => 2.5, "LOI" => 7.0 }
    )
    get atlas_path(q: "glacial clay")
    assert_response :success
    assert_includes response.body, "ATLAS-GLACIAL-1"
  end

  test "MeltPhysicsService computes exact stoichiometric NBO/T, Giordano et al. (2008) VFT viscosity, and Duffy-Ingram optical basicity" do
    # 1. Pure tectosilicates / 1:1 charge-balanced aluminosilicates -> NBO/T = 0.000
    albite = Chemistry::MeltPhysicsService.call({ "SiO2" => 68.74, "Al2O3" => 19.44, "Na2O" => 11.82 })
    anorthite = Chemistry::MeltPhysicsService.call({ "SiO2" => 43.19, "Al2O3" => 36.65, "CaO" => 20.16 })
    kaolinite = Chemistry::MeltPhysicsService.call({ "SiO2" => 46.55, "Al2O3" => 39.50, "LOI" => 13.95 })
    assert_in_delta 0.0, albite.nbo_t, 0.005
    assert_in_delta 0.0, anorthite.nbo_t, 0.005
    assert_in_delta 0.0, kaolinite.nbo_t, 0.005
    assert_equal false, kaolinite.grd_applicable # Al2O3 > 26% outside GRD08 calibration

    # 2. Pure chain inosilicate Diopside (CaMgSi2O6) -> exact NBO/T = 2.000
    diopside = Chemistry::MeltPhysicsService.call({ "SiO2" => 55.49, "CaO" => 25.90, "MgO" => 18.61 })
    assert_in_delta 2.0, diopside.nbo_t, 0.01

    # 3. Pure orthosilicate Forsterite (Mg2SiO4) -> exact NBO/T = 4.000
    forsterite = Chemistry::MeltPhysicsService.call({ "SiO2" => 42.70, "MgO" => 57.30 })
    assert_in_delta 4.0, forsterite.nbo_t, 0.01

    # 4. Published Giordano, Russell & Dingwell (2008) viscosity benchmarks at Cone 10 (1305 °C = 1578.15 K)
    bcr2_ox = Chemistry::CertifiedReferenceMaterials.find("usgs_bcr_2").oxides
    rgm2_ox = Chemistry::CertifiedReferenceMaterials.find("usgs_rgm_2").oxides

    mp_bcr_ox = Chemistry::MeltPhysicsService.call(bcr2_ox, atmosphere: "oxidation", target_cone: "10")
    mp_bcr_red = Chemistry::MeltPhysicsService.call(bcr2_ox, atmosphere: "reduction", target_cone: "10")
    mp_rgm = Chemistry::MeltPhysicsService.call(rgm2_ox, atmosphere: "oxidation", target_cone: "10")

    assert mp_bcr_ox.grd_applicable
    assert mp_rgm.grd_applicable
    assert_in_delta 1.98, mp_bcr_ox.cone_viscosities["10"], 0.15
    assert_in_delta 4.39, mp_rgm.cone_viscosities["10"], 0.15
    # Reduction converts Fe3+ -> Fe2+ modifier, strongly increasing NBO/T while GRD08 pools FeO(T)
    assert_operator mp_bcr_red.nbo_t, :>, mp_bcr_ox.nbo_t + 0.25
    assert_in_delta mp_bcr_ox.cone_viscosities["10"], mp_bcr_red.cone_viscosities["10"], 0.01

    # Strongly peraluminous brick clay (NIST SRM 679, ASI > 4) is flagged sub-liquidus outside GRD08
    srm679_mp = Chemistry::MeltPhysicsService.call(Chemistry::CertifiedReferenceMaterials.find("nist_srm_679").oxides)
    assert_equal false, srm679_mp.grd_applicable

    # Optical basicity increases monotonically from felsic rhyolite (~0.50) to mafic basalt (~0.59) to calcic wood ash (>0.70)
    ash_mp = Chemistry::MeltPhysicsService.call({ "SiO2" => 18.0, "Al2O3" => 3.5, "CaO" => 45.0, "MgO" => 6.0, "K2O" => 8.5, "LOI" => 19.0 })
    assert_operator mp_rgm.optical_basicity, :<, mp_bcr_ox.optical_basicity
    assert_operator mp_bcr_ox.optical_basicity, :<, ash_mp.optical_basicity

    # Boron > 1 mol% triggers explicit GRD08 borosilicate domain caveat
    boron_mp = Chemistry::MeltPhysicsService.call(
      { "SiO2" => 62.0, "Al2O3" => 14.0, "CaO" => 10.0, "Na2O" => 6.0, "LOI" => 0.0 },
      minor_oxides: { "B2O3" => 8.0 }
    )
    assert_equal true, boron_mp.boron_outside_grd_domain
  end

  test "AnalyticalQaService validates Washington/Rollinson 98.0-101.5 wt% closure window and persists QA metadata on Lab imports" do
    ok = Chemistry::AnalyticalQaService.call(
      raw_oxides: { "SiO2" => 73.4, "Al2O3" => 14.0, "Fe2O3" => 1.86, "CaO" => 1.23, "MgO" => 0.28, "Na2O" => 4.14, "K2O" => 4.35, "TiO2" => 0.25, "LOI" => 0.40 }
    )
    assert ok.accepted?
    assert_equal :accepted, ok.status

    low = Chemistry::AnalyticalQaService.call(
      raw_oxides: { "SiO2" => 65.0, "Al2O3" => 14.0, "Fe2O3" => 3.0, "CaO" => 2.0, "MgO" => 1.0, "Na2O" => 2.0, "K2O" => 2.5, "LOI" => 3.5 }
    )
    assert_not low.accepted?
    assert_equal :out_of_bounds_low, low.status
    assert_in_delta 93.0, low.raw_sum_pct, 0.01

    high = Chemistry::AnalyticalQaService.call(
      raw_oxides: { "SiO2" => 74.0, "Al2O3" => 16.0, "Fe2O3" => 3.5, "CaO" => 2.5, "MgO" => 1.5, "Na2O" => 3.0, "K2O" => 3.5, "LOI" => 0.5 }
    )
    assert_not high.accepted?
    assert_equal :out_of_bounds_high, high.status

    # Negative mafic LOI (-0.70%) from FeO oxidation passes cleanly when total is ~98.3%
    mafic_neg_loi = Chemistry::AnalyticalQaService.call(
      raw_oxides: { "SiO2" => 50.8, "Al2O3" => 14.2, "Fe2O3" => 12.4, "CaO" => 9.6, "MgO" => 6.1, "Na2O" => 2.7, "K2O" => 0.9, "TiO2" => 1.8, "P2O5" => 0.25, "MnO" => 0.19, "LOI" => 0.0 },
      negative_apparent_loi: -0.70
    )
    assert mafic_neg_loi.accepted?

    # Lab importer records low-sum QA warning without blocking import
    sample = UserSample.create!(title: "Incomplete Lab Sheet", material_category: :wild_clay)
    res = Lab::VerifiedAssayImporter.call(
      user_sample: sample,
      source_type: :verified_lab_xrf,
      oxides: { "SiO2" => "64.0", "Al2O3" => "15.0", "Fe2O3" => "4.0", "CaO" => "2.0", "MgO" => "1.0", "Na2O" => "1.5", "K2O" => "2.0", "LOI" => "3.5" }
    )
    assert res.success?
    assert_in_delta 93.0, res.assay_result.raw_analytical_sum_pct, 0.05
    assert_equal "out_of_bounds_low", res.assay_result.analytical_sum_qa
    assert res.assay_result.reasoning_log.any? { |l| l.include?("Analytical QA/QC") }
  end

  test "All 9 official USGS and NIST Certified Reference Materials evaluate cleanly and power /methodology and CRM import" do
    evals = Chemistry::CertifiedReferenceMaterials.evaluate_all
    assert_equal 9, evals.size

    by_key = evals.index_by { |e| e.crm.key }
    assert_equal "Basalt", by_key["usgs_bhvo_2"].weathering.tas_volcanic_name
    assert_in_delta 98.1, by_key["nist_srm_97b"].weathering.cia, 0.5
    assert_operator by_key["nist_srm_97b"].normative.total_phyllosilicates_pct, :>, 88.0
    assert_in_delta 51.0, by_key["nist_srm_70a"].weathering.cia, 1.2
    assert_equal true, by_key["usgs_sgr_1b"].weathering.carbonate_capped

    get methodology_path
    assert_response :success
    assert_select "[data-crm-benchmark-section]"
    assert_select "tr[data-crm-row]", count: 9
    assert_select "[data-methodology-tas-svg] svg circle"
    assert_select "[data-methodology-acnk-svg] svg circle"
    assert_select "[data-methodology-bibtex]", text: /giordano2008viscosity/

    get methodology_crm_benchmarks_csv_path
    assert_response :success
    assert_includes response.media_type, "text/csv"
    parsed_csv = CSV.parse(response.body, headers: true)
    assert_equal 9, parsed_csv.size
    srm97b_row = parsed_csv.find { |r| r["code"] == "NIST SRM 97b" }
    assert_nil srm97b_row["iugs_tas_volcanic"], "Sedimentary Flint Clay must not be labeled with an igneous TAS rock name in CSV"

    assert_difference -> { UserSample.count }, 1 do
      post import_methodology_crm_path("usgs_bcr_2")
    end
    imported = UserSample.order(:id).last
    assert_redirected_to sample_path(imported)
    assert_includes imported.title, "USGS BCR-2"
    assert imported.latest_assay_result.verified_lab?
  end

  test "Scientific research exports serialize RFC 7946 GeoJSON, BibTeX (.bib), and tidy Geochemistry CSV while respecting coordinate privacy" do
    unit = GeologicUnit.create!(
      macrostrat_id: 991_501,
      name: "Roslyn Formation Arkose",
      strat_name: "Roslyn Formation",
      age: "Eocene",
      map_scale: "large",
      b_age_ma: 48.0,
      t_age_ma: 41.0,
      source_id: 142,
      lithology: { "raw" => "arkosic sandstone, claystone", "ref_authors" => "Tabor et al.", "ref_year" => "2000" }
    )
    soil = SoilProfile.create!(
      source: "usda_ssurgo",
      mukey: "776655",
      component_name: "Roslyn",
      map_unit_name: "Roslyn loam",
      taxminalogy: "mixed",
      horizons: [ { "hzname" => "Bt", "clay_pct" => 32.0, "silt_pct" => 40.0, "sand_pct" => 28.0, "caco3_pct" => 0.0 } ]
    )
    public_ref = ReferenceAssay.create!(
      source: "georoc",
      external_id: "IEGRS777A",
      rock_type: "granite",
      latitude: 47.22,
      longitude: -120.99,
      oxides: { "SiO2" => 71.0, "Al2O3" => 14.8, "Fe2O3" => 2.4, "CaO" => 1.8, "MgO" => 0.6, "Na2O" => 3.6, "K2O" => 4.1, "LOI" => 1.7 },
      raw_metadata: { "igsn" => "IEGRS777A", "doi" => "10.1093/petrology/test1" }
    )
    fuzzed_ref = ReferenceAssay.create!(
      source: "community_verified_xrf",
      external_id: "SECRET-CLAIM-ID",
      rock_type: "kaolin_clay",
      coordinate_privacy: :fuzzed_2km,
      latitude: 47.23,
      longitude: -121.00,
      oxides: { "SiO2" => 58.0, "Al2O3" => 24.0, "Fe2O3" => 2.5, "CaO" => 0.8, "MgO" => 0.7, "Na2O" => 0.9, "K2O" => 2.6, "LOI" => 10.5 },
      raw_metadata: { "igsn" => "PRIVATEIGSN99" }
    )

    sample = UserSample.create!(
      title: "Cle Elum Arkosic Clay",
      material_category: :wild_clay,
      latitude: 47.1954,
      longitude: -120.9392,
      geologic_unit: unit,
      soil_profile: soil
    )
    sample.assay_results.create!(
      source_type: :spatial_heuristic_estimate,
      confidence_score: 0.78,
      oxides: {
        "SiO2" => 62.4, "Al2O3" => 19.6, "Fe2O3" => 4.2, "CaO" => 1.4,
        "MgO" => 1.1, "Na2O" => 1.6, "K2O" => 2.8, "TiO2" => 0.7,
        "P2O5" => 0.1, "MnO" => 0.1, "LOI" => 6.0
      },
      spatial_provenance: {
        "strategy" => "same_unit_polygon",
        "sample_count" => 2,
        "kish_n_eff" => 1.9,
        "matched_assay_ids" => [ public_ref.id, fuzzed_ref.id ]
      },
      reasoning_log: [ "Tier 0 hit inside Roslyn Formation." ]
    )

    # 1. RFC 7946 GeoJSON export
    get sample_geojson_export_path(sample, download: 1)
    assert_response :success
    assert_includes response.media_type, "application/geo+json"
    assert_includes response.headers["Content-Disposition"], "attachment; filename=\"cle-elum-arkosic-clay.geojson\""
    geojson = JSON.parse(response.body)
    assert_equal "Feature", geojson["type"]
    assert_equal "Point", geojson.dig("geometry", "type")
    # RFC 7946 [longitude, latitude] order!
    coords = geojson.dig("geometry", "coordinates")
    assert_in_delta(-120.9392, coords[0], 0.0001)
    assert_in_delta(47.1954, coords[1], 0.0001)
    assert_equal "heuristic_calibration_index", geojson.dig("properties", "assay", "score_type")
    assert_not_nil geojson.dig("properties", "ceramic_thermochemistry", "melt_physics_oxidation", "nbo_t")
    specimens_json = geojson.dig("properties", "provenance", "contributing_specimens").to_json
    assert_includes specimens_json, "IEGRS777A"
    assert_not_includes specimens_json, "PRIVATEIGSN99"
    assert_not_includes specimens_json, "SECRET-CLAIM-ID"

    # 2. BibTeX (.bib) export
    get sample_citations_export_path(sample, download: 1)
    assert_response :success
    assert_includes response.media_type, "application/x-bibtex"
    assert_includes response.body, "@misc{macrostrat_unit_991501"
    assert_includes response.body, "@misc{usda_nrcs_ssurgo_776655"
    assert_includes response.body, "10.1093/petrology/test1"
    assert_includes response.body, "@article{giordano2008viscosity"
    assert_not_includes response.body, "PRIVATEIGSN99"

    # 3. Scientific CSV export
    get sample_csv_export_path(sample, download: 1)
    assert_response :success
    assert_includes response.media_type, "text/csv"
    rows = CSV.parse(response.body, headers: true)
    assert_equal 1, rows.size
    assert_equal "Cle Elum Arkosic Clay", rows.first["title"]
    assert rows.first["nbo_t_ox"].present?
    assert rows.first["cia"].present?
  end
end
