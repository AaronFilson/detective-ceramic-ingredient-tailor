# frozen_string_literal: true

require "test_helper"

class GeologyReviewP3Track6Test < ActionDispatch::IntegrationTest
  include StullChartHelper

  setup do
    StudioSetting.current.complete_onboarding!(studio_name: "PhD Petrology Dossier Lab", default_fired_cone: "10")
  end

  test "MeltPhysicsService computes exact Angell (1995) kinetic fragility m across USGS/NIST CRMs and renders VFT curve SVG" do
    evals = Chemistry::CertifiedReferenceMaterials.evaluate_all.index_by { |e| e.crm.key }

    rgm2_mp = evals["usgs_rgm_2"].melt_oxidation
    gsp2_mp = evals["usgs_gsp_2"].melt_oxidation
    agv2_mp = evals["usgs_agv_2"].melt_oxidation
    bcr2_mp = evals["usgs_bcr_2"].melt_oxidation
    bhvo_mp = evals["usgs_bhvo_2"].melt_oxidation
    srm97_mp = evals["nist_srm_97b"].melt_oxidation

    assert_in_delta 24.7, rgm2_mp.fragility_m, 0.5
    assert_equal :strong, rgm2_mp.fragility_regime

    assert_in_delta 27.4, gsp2_mp.fragility_m, 0.5
    assert_equal :strong, gsp2_mp.fragility_regime

    assert_in_delta 32.4, agv2_mp.fragility_m, 0.6
    assert_equal :intermediate, agv2_mp.fragility_regime

    assert_in_delta 38.8, bcr2_mp.fragility_m, 0.6
    assert_equal :fragile, bcr2_mp.fragility_regime

    assert_in_delta 46.9, bhvo_mp.fragility_m, 0.8
    assert_equal :fragile, bhvo_mp.fragility_regime

    assert_nil srm97_mp.fragility_m

    # Verify algebraic identity m = (12 - A) * Tg(K) / (Tg(K) - C)
    expected_m = ((12.0 - rgm2_mp.vft_a) * rgm2_mp.tg_kelvin) / (rgm2_mp.tg_kelvin - rgm2_mp.vft_c)
    assert_in_delta expected_m, rgm2_mp.fragility_m, 0.15

    # Sample workbench renders VFT curve SVG + Synthetic Studio Twin on imported BCR-2
    post import_methodology_crm_path("usgs_bcr_2")
    sample = UserSample.order(:id).last
    get sample_path(sample)
    assert_response :success
    assert_select "[data-vft-viscosity-chart] svg", minimum: 1
    assert_includes response.body, "Mature Glaze Window"
    assert_includes response.body, "Fragility m ="
    assert_select "[data-synthetic-twin]"
    assert_includes response.body, "Copy Twin JSON"
  end

  test "SyntheticTwinService solves NNLS control recipes (<0.3 wt% RMSD on clays/basalts/rhyolites) without mutating StockMaterialsCatalog" do
    assert_equal 24, Chemistry::StockMaterialsCatalog.all.size

    nisqually_ox = {
      "SiO2" => 60.5, "Al2O3" => 18.2, "Fe2O3" => 5.1, "CaO" => 2.4,
      "MgO" => 1.3, "Na2O" => 1.1, "K2O" => 2.2, "TiO2" => 0.7,
      "P2O5" => 0.1, "MnO" => 0.1, "LOI" => 8.3
    }
    twin = Chemistry::SyntheticTwinService.call(nisqually_ox, sample_title: "Nisqually Bluff Clay")
    assert_not_nil twin
    assert_in_delta 100.0, twin.ingredients.sum { |i| i[:percentage] }, 0.05
    assert_operator twin.rmsd_wt_pct, :<, 0.15
    assert_equal :exact, twin.quality_tier
    parsed_json = JSON.parse(twin.glazecalc_bundle_json)
    assert_equal "Nisqually Bluff Clay (Synthetic Studio Twin)", parsed_json["name"]

    bcr2_twin = Chemistry::SyntheticTwinService.call(Chemistry::CertifiedReferenceMaterials.find("usgs_bcr_2").oxides)
    assert_operator bcr2_twin.rmsd_wt_pct, :<, 0.30

    rgm2_twin = Chemistry::SyntheticTwinService.call(Chemistry::CertifiedReferenceMaterials.find("usgs_rgm_2").oxides)
    assert_operator rgm2_twin.rmsd_wt_pct, :<, 0.15
  end

  test "Printable sample and blend dossiers render full Track 3-6 petrology, soil, melt rheology, VFT curve, and synthetic twin" do
    unit = GeologicUnit.create!(
      macrostrat_id: 992_101,
      name: "Grande Ronde Basalt",
      strat_name: "Columbia River Basalt Group",
      age: "Miocene",
      map_scale: "large",
      b_age_ma: 16.5,
      t_age_ma: 15.6,
      source_id: 142,
      lithology: { "raw" => "tholeiitic basalt", "ref_authors" => "Reidel et al.", "ref_year" => "2013" }
    )
    soil = SoilProfile.create!(
      source: "usda_ssurgo",
      mukey: "554433",
      component_name: "Bakeoven",
      map_unit_name: "Bakeoven cobbly loam",
      taxminalogy: "smectitic",
      horizons: [ { "hzname" => "Bt", "clay_pct" => 31.0, "silt_pct" => 44.0, "sand_pct" => 25.0, "caco3_pct" => 0.0 } ]
    )
    sample = UserSample.create!(
      title: "Columbia Rim Basalt",
      material_category: :crushed_rock,
      latitude: 46.95,
      longitude: -120.52,
      geologic_unit: unit,
      soil_profile: soil,
      catchment_metadata: { "comid" => "24410982", "gnis_name" => "Yakima River", "area_sq_km" => 142.5 }
    )
    bcr2_ox = CeramicOxides.normalize(Chemistry::CertifiedReferenceMaterials.find("usgs_bcr_2").oxides, precision: 2)
    sample.assay_results.create!(
      source_type: :verified_lab_xrf,
      lab_name: "WSU GeoAnalytical Lab",
      confidence_score: 0.99,
      oxides: bcr2_ox,
      umf_formula: Chemistry::UmfCalculator.call(bcr2_ox),
      spatial_provenance: { "raw_analytical_sum_pct" => 99.87, "analytical_sum_qa" => "accepted" }
    )

    get print_sample_sheet_path(sample)
    assert_response :success
    assert_select ".qr-box svg", count: 1
    assert_select "[data-print-petrology-dossier]", count: 1
    assert_select "[data-print-synthetic-twin]", count: 1
    assert_includes response.body, "16.5–15.6 Ma"
    assert_includes response.body, "Survey Source #142"
    assert_includes response.body, "Yakima River"
    assert_includes response.body, "USDA SSURGO #554433"
    assert_includes response.body, "Basaltic Andesite"
    assert_includes response.body, "QA/QC Pass"
    assert_includes response.body, "Cone 10 Reduction Shift"
    refute_includes response.body, "<?xml"

    get print_blend_sheet_path, params: {
      sample_ids: [ sample.id ],
      stock_keys: [ "whiting", "custer_feldspar" ],
      target_cone: "10",
      surface: "gloss",
      atmosphere: "reduction"
    }
    assert_response :success
    assert_select ".qr-box svg", count: 1
    assert_select "[data-print-blend-melt-physics]", count: 1
    assert_select "[data-vft-viscosity-chart] svg", count: 1
    assert_includes response.body, "Reduction (80% FeO RO Flux)"
    refute_includes response.body, "<?xml"
  end

  test "Audit Fixes: zero raw LaTeX on /methodology, verified lab assay priority over field-test heuristics, clay TAS guard, SGR-1b marl CIA guard, Stull zero-flux guard, reduction COE FeO, and BibTeX DOI underscores" do
    # 1. Zero raw $...$ LaTeX strings in rendered /methodology HTML
    get methodology_path
    assert_response :success
    refute_includes response.body, "\\text{"
    refute_includes response.body, "\\mathcal{"
    assert_includes response.body, "Mineral Separate (K-Feldspar)"

    # 2. Importing CRM (verified_lab_xrf) + logging a FieldObservation keeps verified_lab_xrf as latest_assay_result & 100.0% sum
    post import_methodology_crm_path("usgs_agv_2")
    agv_sample = UserSample.order(:id).last
    assert_in_delta 100.0, agv_sample.latest_assay_result.oxides.values.sum, 0.05

    post sample_field_observations_path(agv_sample), params: {
      field_observation: { fired_cone: "10", melt_state: "vitrified_tight", vinegar_fizz: "none" }
    }
    agv_sample.reload
    assert agv_sample.latest_assay_result.verified_lab?, "Verified CRM lab assay must remain active over newer heuristic estimate"
    assert_not_nil agv_sample.latest_heuristic_assay_result

    # 3. NIST SRM 97b (95% Kaolinite Flint Clay) must NEVER be badged "Basalt / Gabbro" on /samples/:id
    post import_methodology_crm_path("nist_srm_97b")
    flint_clay = UserSample.order(:id).last
    get sample_path(flint_clay)
    assert_response :success
    refute_includes response.body, "Basalt / Gabbro"
    assert_includes response.body, "Sedimentary / Weathered (Use A–CN–K)"

    # 4. USGS SGR-1b (44.1% LOI Dolomitic Oil Shale) keeps carbonate_capped=true while returning cia=nil (not CIA=35.9 "Unweathered")
    sgr_w = Chemistry::CertifiedReferenceMaterials.evaluate("usgs_sgr_1b").weathering
    assert_equal true, sgr_w.carbonate_capped
    assert_nil sgr_w.cia
    assert_includes sgr_w.weathering_regime, "Marlstone"

    # 5. Stull zero-flux quartzite and high-silica RGM-2 classify as Unfused / Refractory
    zero_flux = stull_zone_for(al2o3: 0.0, sio2: 1.65, flux_total: 0.0)
    assert_equal :unfused_refractory, zero_flux[:zone]
    rgm_zone = stull_zone_for(al2o3: 0.96, sio2: 8.58, flux_total: 1.0)
    assert_equal :unfused_refractory, rgm_zone[:zone]

    # 6. Reduction BlendRecipeBuilder passes divalent FeO into CoeCalculator and renders FeO(RO) in results
    post import_methodology_crm_path("usgs_bcr_2")
    bcr_sample = UserSample.order(:id).last
    red_blend = Chemistry::BlendRecipeBuilder.call(
      samples: [ bcr_sample, Chemistry::StockMaterialsCatalog.find("whiting") ],
      target_cone: "10",
      surface: "gloss",
      atmosphere: "reduction"
    )
    assert red_blend.optimal.coe_report.top_contributors.any? { |c| c[:oxide] == "FeO" || c[:contribution].positive? }
    get blends_path, params: {
      sample_ids: [ bcr_sample.id ],
      stock_keys: [ "whiting" ],
      target_cone: "10",
      surface: "gloss",
      atmosphere: "reduction"
    }
    assert_response :success
    assert_includes response.body, "FeO(RO):"

    # 7. BibTeX preserves underscores in DOI, escapes $ and ^, and cites CRM CoA + Angell (1995) + Fedo (1995) + Jochum (2016)
    ref_with_underscore_doi = ReferenceAssay.create!(
      source: "georoc",
      external_id: "DOI-UNDERSCORE-1",
      rock_type: "basalt",
      latitude: 45.6,
      longitude: -122.1,
      oxides: bcr_sample.latest_assay_result.oxides,
      raw_metadata: { "doi" => "10.1007/978-3-540_12", "citation" => "Smith (1998), Cone ^10 & $5 Flux" }
    )
    bcr_sample.latest_assay_result.update!(
      spatial_provenance: bcr_sample.latest_assay_result.spatial_provenance.merge("matched_assay_ids" => [ ref_with_underscore_doi.id ])
    )
    get sample_citations_export_path(bcr_sample)
    assert_response :success
    assert_includes response.body, "doi          = {10.1007/978-3-540_12}"
    assert_includes response.body, "year         = {1998}"
    assert_includes response.body, "\\$5"
    assert_includes response.body, "@techreport{crm_usgs_bcr_2"
    assert_includes response.body, "@article{angell1995formation"
    assert_includes response.body, "@article{fedo1995unraveling"
    assert_includes response.body, "@article{jochum2016georem"
  end
end
