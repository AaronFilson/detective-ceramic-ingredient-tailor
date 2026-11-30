# frozen_string_literal: true

require "test_helper"
require "csv"
require "stringio"

class GeologyReviewP8Track11Test < ActionDispatch::IntegrationTest
  include SamplesHelper

  setup do
    WebMock.reset!
    Rails.cache.clear
  end

  test "CIPW normative mineralogy restores Hypersthene (Opx) on mafic CRMs (BCR-2, BHVO-2) via Middlemost ferric bounds" do
    bcr2 = Chemistry::CertifiedReferenceMaterials.evaluate("usgs_bcr_2")
    bhvo2 = Chemistry::CertifiedReferenceMaterials.evaluate("usgs_bhvo_2")

    bcr_mins = bcr2.normative.minerals.index_by { |m| m[:key] }
    bhvo_mins = bhvo2.normative.minerals.index_by { |m| m[:key] }

    assert_equal :cipw_igneous, bcr2.normative.mode
    assert_operator bcr_mins.dig("hypersthene", :percent).to_f, :>=, 12.0,
      "Expected BCR-2 quartz-hypersthene tholeiite norm to retain >=12% Hypersthene, got #{bcr_mins.inspect}"
    assert_operator bcr_mins.dig("magnetite", :percent).to_f, :<=, 6.0

    assert_equal :cipw_igneous, bhvo2.normative.mode
    assert_operator bhvo_mins.dig("hypersthene", :percent).to_f, :>=, 10.0
    assert_operator bhvo_mins.dig("diopside", :percent).to_f, :>=, 15.0
  end

  test "CRM precision, NIST SRM 679 LCT pathfinder guard, Shand ASI redox invariance, and topological phosphate NBO/T" do
    srm97b = Chemistry::CertifiedReferenceMaterials.evaluate("nist_srm_97b")
    assert_in_delta 98.1, srm97b.weathering.cia, 0.05

    srm679 = Chemistry::CertifiedReferenceMaterials.evaluate("nist_srm_679")
    codes_679 = srm679.hazard_report.alerts.map { |a| a[:code] }
    assert_not_includes codes_679, "lct_pegmatite_pathfinder",
      "Ferruginous brick clay NIST SRM 679 (12.94% Fe2O3, Li = 72 ppm) must not false-trigger LCT pegmatite alert"
    assert_equal false, srm679.melt_oxidation.grd_applicable
    assert_equal false, srm679.melt_reduction.grd_applicable
    assert_in_delta srm679.melt_oxidation.asi, srm679.melt_reduction.asi, 0.01

    # AlPO4 berlinite is a fully polymerized Q4 tectosilicate (NBO/T = 0.000)
    berlinite = Chemistry::MeltPhysicsService.call("Al2O3" => 41.80, "P2O5" => 58.20)
    assert_in_delta 0.0, berlinite.nbo_t, 0.01

    # Ca3(PO4)2 whitlockite/bone-ash orthophosphate monomer has exact NBO/T = 4.000
    tricalcium_phosphate = Chemistry::MeltPhysicsService.call("CaO" => 54.22, "P2O5" => 45.78)
    assert_in_delta 4.0, tricalcium_phosphate.nbo_t, 0.01

    # Pure CaCO3 whiting has zero tetrahedral formers -> Non-Silicate Modifier (never Tectosilicate)
    whiting_mp = Chemistry::MeltPhysicsService.call("CaO" => 56.03, "LOI" => 43.97)
    assert_equal :non_silicate_modifier, whiting_mp.polymerization_regime
    assert_in_delta 4.0, whiting_mp.nbo_t, 0.01

    # Pure Talc (31.88% MgO -> 33.5% anhydrous MgO > 30% GRD08 limit) is flagged sub-liquidus
    talc_mp = Chemistry::MeltPhysicsService.call(Chemistry::StockMaterialsCatalog.find("talc").oxides)
    assert_equal false, talc_mp.grd_applicable
  end

  test "LevigationSimulatorService enforces exact mass conservation, Cu2CO3(OH)2 stoichiometry, and compounded shrinkage" do
    saprolite_ox = {
      "SiO2" => 67.5, "Al2O3" => 19.0, "Fe2O3" => 1.2, "CaO" => 0.4,
      "MgO" => 0.3, "Na2O" => 1.5, "K2O" => 3.5, "TiO2" => 0.4, "P2O5" => 0.05, "MnO" => 0.02, "LOI" => 6.13
    }
    norm_raw = CeramicOxides.normalize(saprolite_ox)
    lev = Chemistry::LevigationSimulatorService.call(norm_raw, material_category: "wild_clay")
    assert_not_nil lev
    fine_frac = lev.estimated_fine_yield_pct / 100.0
    coarse_frac = 1.0 - fine_frac

    CeramicOxides::KEYS.each do |ox|
      reconstructed = (fine_frac * lev.levigated_oxides[ox]) + (coarse_frac * lev.coarse_sand_oxides[ox])
      assert_in_delta norm_raw[ox], reconstructed, 0.6, "Mass balance drift on #{ox}"
    end

    cu_carb = Chemistry::BlendRecipeBuilder::STUDIO_COLORANT_BY_KEY.fetch("copper_carbonate")
    assert_in_delta 71.95, cu_carb.minor_oxides["CuO"], 0.05
    assert_in_delta 28.05, cu_carb.oxides["LOI"], 0.05

    sample = UserSample.create!(title: "Shrinkage Test Clay", material_category: :wild_clay)
    obs = sample.field_observations.create!(drying_shrinkage_percent: 10.0, firing_shrinkage_percent: 10.0)
    assert_in_delta 19.0, obs.effective_total_shrinkage, 0.01
  end

  test "Cell-level Kish n_eff, non-overlapping petrogenetic families, and 10% HCl precedence over vinegar" do
    # 15 co-located drillhole samples in 1 spatial cell must yield kish_n_eff == 1.0, not 15.0!
    15.times do |i|
      ReferenceAssay.create!(
        source: "usgs_ngdb",
        external_id: "DRILL-COLLOC-#{i}",
        rock_type: "glacial_clay",
        latitude: 47.2500,
        longitude: -122.4400,
        oxides: {
          "SiO2" => 59.0 + (i * 0.05), "Al2O3" => 18.0, "Fe2O3" => 6.0, "CaO" => 2.5,
          "MgO" => 2.0, "Na2O" => 1.8, "K2O" => 2.4, "TiO2" => 0.8, "P2O5" => 0.15, "MnO" => 0.10, "LOI" => 7.25 - (i * 0.05)
        }
      )
    end

    clustered_sample = UserSample.create!(
      title: "Single-Core Clustered Clay",
      material_category: :wild_clay,
      latitude: 47.2500,
      longitude: -122.4400
    )
    est = Inference::BaselineEstimatorService.call(clustered_sample)
    assert_equal 15, est.sample_count
    assert_equal 1, est.unique_spatial_cells
    assert_in_delta 1.0, est.kish_n_eff, 0.01

    # Nepheline syenite must never pool granite; rhyolite must never pool basalt
    ReferenceAssay.create!(
      source: "nrcan_canada",
      external_id: "TEST-GRANITE-ONLY",
      rock_type: "granite",
      latitude: 44.6780,
      longitude: -77.9500,
      oxides: { "SiO2" => 73.0, "Al2O3" => 14.0, "Fe2O3" => 1.5, "CaO" => 1.2, "MgO" => 0.3, "Na2O" => 3.5, "K2O" => 5.5, "LOI" => 1.0 }
    )
    neph_unit = GeologicUnit.create!(macrostrat_id: 991_811, name: "Blue Mountain", lithology: { "raw" => "nepheline syenite" })
    neph_sample = UserSample.create!(
      title: "Nepheline Syenite Test",
      material_category: :crushed_rock,
      latitude: 44.6775,
      longitude: -77.9492,
      geologic_unit: neph_unit
    )
    neph_est = Inference::BaselineEstimatorService.call(neph_sample)
    assert_not_includes neph_est.matched_assay_ids, ReferenceAssay.find_by!(external_id: "TEST-GRANITE-ONLY").id

    # High-CaO limestone with default untouched vinegar_fizz (:none) must NOT suppress normative calcite
    lime_sample = UserSample.create!(title: "Orcas Limestone", material_category: :crushed_rock)
    lime_sample.field_observations.create! # defaults vinegar_fizz to :none, hcl_powder_fizz nil
    lime_ox = { "SiO2" => 5.2, "Al2O3" => 1.45, "Fe2O3" => 0.65, "CaO" => 50.8, "MgO" => 1.25, "LOI" => 40.65 }
    constraints = lime_sample.carbonate_constraints(lime_ox)
    assert_equal false, constraints[:calcite_free]

    # Powdered 10% HCl == "cold_intact" overrides default vinegar_fizz == "none" in ObservationModifierService
    marl_ranges = Inference::BaselineEstimatorService::CATEGORY_DEFAULT_RANGES["wild_clay"].deep_dup
    obs_hcl = lime_sample.field_observations.build(vinegar_fizz: :none, hcl_powder_fizz: "cold_intact")
    mod = Inference::ObservationModifierService.call(marl_ranges, obs_hcl)
    assert_operator mod.oxides["CaO"], :>, 4.5
  end

  test "Pedogenic horizon decoder, SSURGO cotaxfmmin SQL, Top5 DS-801 import, minor-oxide closure, BibTeX escaping, and seed stoichiometry" do
    # 1. Per-segment horizon decoding: Bs/Cs must NOT concatenate s+s into 'ss' slickensides!
    decoded_bs_cs = decode_pedogenic_horizon("Bs/Cs")
    assert_not_includes decoded_bs_cs.to_s, "slickensides"
    assert_includes decoded_bs_cs.to_s, "sesquioxide"

    decoded_disc = decode_pedogenic_horizon("Bt/2Cr")
    assert_includes decoded_disc.to_s, "2nd parent material (2C)"
    assert_includes decoded_disc.to_s, "argillic"
    assert_includes decoded_disc.to_s, "saprolitic"

    # 2. USDA SSURGO SQL queries cotaxfmmin (not non-existent c.taxminalogy)
    sql = Clients::UsdaSsurgoClient.new.send(:build_sda_query, 47.2529, -122.4443)
    assert_includes sql, "FROM cotaxfmmin"
    assert_not_includes sql, "c.taxminalogy"

    # 3. UsgsDs801Importer imports Top5 (0-5 cm) rows without QXRD via mass-balance SiO2
    top5_csv = <<~CSV
      SiteID,Latitude,Longitude,Horizon,Al_Pct,Ca_Pct,Fe_Pct,K_Pct,Mg_Pct,Na_Pct,P_Pct,Ti_Pct,Mn_ppm,C_Org_Pct
      DS801-TOP5-TEST,47.2600,-122.4500,Top5,7.80,1.60,3.80,1.55,1.10,1.65,0.08,0.45,650,2.20
    CSV
    ds_res = Ingestion::UsgsDs801Importer.new(StringIO.new(top5_csv)).call
    assert_equal 1, ds_res.created
    top5_rec = ReferenceAssay.find_by!(source: "usgs_ds801", external_id: "DS801-TOP5-TEST-TOP5")
    assert_operator top5_rec.oxides["SiO2"], :>, 55.0

    # 4. VerifiedAssayImporter preserves explicit Li2O wt% without double-renormalizing majors to 100%
    spod_sample = UserSample.create!(title: "Wild Spodumene Separate", material_category: :crushed_rock)
    spod_csv = "Oxide,Wt%\nSiO2,64.50\nAl2O3,27.20\nFe2O3,0.30\nNa2O,0.35\nK2O,0.20\nLOI,0.15\nLi2O,7.30\n"
    imp_res = Lab::VerifiedAssayImporter.call(user_sample: spod_sample, csv_file: spod_csv, lab_name: "SGS")
    assert imp_res.success?
    assert_in_delta 92.70, imp_res.assay_result.oxides.values.sum, 0.05
    assert_in_delta 7.30, imp_res.assay_result.minor_oxides["Li2O"], 0.05
    glazecalc_mat = Exporters::GlazecalcMaterialSerializer.call(imp_res.assay_result)
    assert_in_delta 7.30, glazecalc_mat["analysis"]["Li2O"], 0.05

    # 5. BibtexCitationSerializer single-pass escaping & URL '#' protection
    tricky_sample = UserSample.create!(
      title: "Test \\ Backslash ^ Caret ~5% & #1",
      material_category: :crushed_rock,
      geologic_unit: GeologicUnit.create!(macrostrat_id: 771_234, name: "St Austell #2")
    )
    tricky_sample.assay_results.create!(
      source_type: :verified_lab_xrf,
      oxides: { "SiO2" => 70.0, "Al2O3" => 16.0, "K2O" => 8.0, "Na2O" => 4.0, "LOI" => 2.0 },
      umf_formula: Chemistry::UmfCalculator.call("SiO2" => 70.0, "Al2O3" => 16.0, "K2O" => 8.0, "Na2O" => 4.0, "LOI" => 2.0),
      confidence_score: 0.98
    )
    bib = Exporters::BibtexCitationSerializer.call(tricky_sample)
    assert_includes bib, "\\textbackslash{}"
    assert_includes bib, "\\textasciicircum{}"
    assert_includes bib, "\\textasciitilde{}5\\%"
    assert_not_includes bib, "\\textbackslash\\{\\}"
    assert_includes bib, "https://macrostrat.org/sift/\\#/map_object/771234"

    # 6. Stoichiometric audit across all 56 rows of db/seeds/international_reference_assays.csv
    intl_rows = CSV.read(Rails.root.join("db/seeds/international_reference_assays.csv"), headers: true)
    assert_equal 56, intl_rows.size
    intl_rows.each do |row|
      sio2_bulk = row["SiO2"].to_f
      xrd_sio2 = (row["quartz"].to_f * 1.0) +
                 (row["kaolinite"].to_f * 0.4655) +
                 (row["illite"].to_f * 0.490) +
                 (row["halloysite"].to_f * 0.4655) +
                 (row["smectite"].to_f * 0.545) +
                 (row["chlorite"].to_f * 0.285) +
                 (row["k_feldspar"].to_f * 0.6476) +
                 (row["plagioclase"].to_f * 0.650)
      assert_operator xrd_sio2, :<=, sio2_bulk + 1.5,
        "Row #{row['external_id']} XRD SiO2 (#{xrd_sio2.round(2)}%) exceeds bulk SiO2 (#{sio2_bulk}%)"
    end
  end
end
