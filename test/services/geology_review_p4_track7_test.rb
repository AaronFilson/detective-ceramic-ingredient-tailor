# frozen_string_literal: true

require "test_helper"

class GeologyReviewP4Track7Test < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    StudioSetting.current.complete_onboarding!(
      studio_name: "Rockhound & Petrology Lab",
      default_fired_cone: "10"
    )
  end

  test "Track 7A: import_crm passes (lat, lng) to MineralOccurrenceLookupJob, gates SSURGO off crushed_rock, fixes Fe2O3 > 9% truncation, and emits Glazecalc v1 twin JSON" do
    crm = Chemistry::CertifiedReferenceMaterials.find("usgs_bcr_2")
    SoilProfile.create!(
      source: "usda_ssurgo",
      mukey: "777111",
      component_name: "Boring",
      map_unit_name: "Boring silt loam",
      latitude: crm.latitude,
      longitude: crm.longitude,
      horizons: [ { "hzname" => "Bt", "clay_pct" => 35.0, "silt_pct" => 40.0, "sand_pct" => 25.0, "caco3_pct" => 0.0 } ]
    )

    assert_enqueued_with(job: MineralOccurrenceLookupJob, args: [ crm.latitude, crm.longitude ]) do
      post import_methodology_crm_path("usgs_bcr_2")
    end
    bcr_sample = UserSample.order(:id).last
    assert_equal "crushed_rock", bcr_sample.material_category
    assert_nil bcr_sample.soil_profile_id, "Crushed-rock basalt CRM should not auto-attach agricultural SSURGO soil horizons"

    # High-iron basalt (>9% Fe2O3) must NOT have Fe2O3 truncated down to 8.8% when dark/red color is logged
    high_fe_ranges = {
      "SiO2"  => { "min" => 50.0, "q1" => 52.0, "median" => 54.0, "q3" => 56.0, "max" => 58.0 },
      "Al2O3" => { "min" => 12.0, "q1" => 13.0, "median" => 13.5, "q3" => 14.5, "max" => 15.5 },
      "Fe2O3" => { "min" => 11.0, "q1" => 12.5, "median" => 13.8, "q3" => 14.8, "max" => 16.0 },
      "CaO"   => { "min" => 6.0,  "q1" => 6.8,  "median" => 7.1,  "q3" => 8.0,  "max" => 9.0 },
      "MgO"   => { "min" => 3.0,  "q1" => 3.3,  "median" => 3.6,  "q3" => 4.2,  "max" => 5.0 },
      "Na2O"  => { "min" => 2.5,  "q1" => 2.9,  "median" => 3.2,  "q3" => 3.5,  "max" => 4.0 },
      "K2O"   => { "min" => 1.2,  "q1" => 1.5,  "median" => 1.8,  "q3" => 2.1,  "max" => 2.5 },
      "TiO2"  => { "min" => 1.8,  "q1" => 2.0,  "median" => 2.2,  "q3" => 2.4,  "max" => 2.8 },
      "P2O5"  => { "min" => 0.2,  "q1" => 0.3,  "median" => 0.35, "q3" => 0.4,  "max" => 0.5 },
      "MnO"   => { "min" => 0.1,  "q1" => 0.15, "median" => 0.20, "q3" => 0.25, "max" => 0.3 },
      "LOI"   => { "min" => 0.1,  "q1" => 0.15, "median" => 0.25, "q3" => 0.5,  "max" => 1.0 }
    }
    dark_obs = bcr_sample.field_observations.build(raw_color: "dark iron black", fired_color: "dark mahogany brown")
    mod = Inference::ObservationModifierService.call(high_fe_ranges, dark_obs, material_category: "crushed_rock")
    assert_operator mod.oxides["Fe2O3"], :>=, 13.5, "High-iron basalt Fe2O3 must not be capped at 8.8-9.0%"

    # SyntheticTwinService emits standard glazecalc-export v1 JSON envelope
    twin = Chemistry::SyntheticTwinService.call(bcr_sample.latest_assay_result.oxides, sample_title: bcr_sample.title)
    twin_json = JSON.parse(twin.glazecalc_bundle_json)
    assert_equal "glazecalc-export", twin_json["format"]
    assert_equal 1, twin_json["version"]
    assert twin_json.dig("records", "materials").is_a?(Array)
    assert twin_json.dig("records", "recipes").is_a?(Array)
    assert_equal "#{bcr_sample.title} (Synthetic Studio Twin)", twin_json.dig("records", "recipes", 0, "title")

    # Crushed-rock print sheet renders Hard-Rock Mineralogy & Comminution worksheet instead of 100 mm Plastic Shrinkage Bar
    get print_sample_sheet_path(bcr_sample)
    assert_response :success
    assert_select "[data-print-rock-worksheet]", count: 1
    refute_includes response.body, "Plastic Wet Scribed Length"
  end

  test "Track 7A UX: Step 3 places Oxide Wt% Table and Studio Exports above Petrology Diagnostics, and PATCH /setup/persona persists Studio vs Petrology view mode" do
    post import_methodology_crm_path("usgs_agv_2")
    sample = UserSample.order(:id).last

    get sample_path(sample)
    assert_response :success
    body = response.body
    oxide_idx = body.index("data-oxide-breakdown-section")
    export_idx = body.index("data-export-actions-card")
    petrology_idx = body.index("data-petrology-accordion")
    assert_not_nil oxide_idx
    assert_not_nil export_idx
    assert_not_nil petrology_idx
    assert_operator oxide_idx, :<, petrology_idx, "Oxide Wt% Breakdown Table must render above Petrology Diagnostics"
    assert_operator export_idx, :<, petrology_idx, "Studio Export bar must render above Petrology Diagnostics"
    assert_select "[data-persona-switcher] [data-persona-button='studio'][aria-pressed='true']"

    patch persona_setup_path, params: { workbench_persona: "petrology" }, as: :json
    assert_response :success
    assert_equal "petrology", StudioSetting.current.reload.workbench_persona

    get sample_path(sample)
    assert_response :success
    assert_select "[data-persona-switcher] [data-persona-button='petrology'][aria-pressed='true']"
    assert_select "details[data-petrology-accordion][open]"
  end

  test "Track 7B: Hand-specimen mineralogy kit distinguishes Dolomite via powdered HCl, flags SG > 4.05 heavy spars / scarlet Hg-As streak / uranyl UV / spodumene expansion, and renders Gem-to-Gangue locality translator" do
    MineralOccurrence.create!(
      source: "usgs_mrds",
      external_id: "MRDS-PEG-900",
      name: "Spokane Mountain LCT Pegmatite",
      deposit_type: "Zoned granitic pegmatite",
      commodities: [ "feldspar", "lithium", "beryllium" ],
      minerals: [ "microcline", "cleavelandite", "spodumene", "beryl", "fluorite" ],
      latitude: 47.62,
      longitude: -117.12
    )

    dolomitic_marl = UserSample.create!(
      title: "Stevens County Dolostone Marl",
      material_category: :wild_clay,
      latitude: 47.61,
      longitude: -117.11
    )
    marl_oxides = {
      "SiO2" => 36.0, "Al2O3" => 9.0, "Fe2O3" => 2.5, "CaO" => 15.5,
      "MgO" => 10.5, "Na2O" => 0.4, "K2O" => 1.5, "TiO2" => 0.4,
      "P2O5" => 0.1, "MnO" => 0.1, "LOI" => 24.0
    }
    dolomitic_marl.assay_results.create!(
      source_type: :verified_lab_xrf,
      lab_name: "WSU XRF",
      confidence_score: 0.99,
      oxides: marl_oxides,
      umf_formula: Chemistry::UmfCalculator.call(marl_oxides)
    )

    # Cold vinegar = none + 10% HCl = powdered_only -> suppresses Calcite while preserving Dolomite!
    post sample_field_observations_path(dolomitic_marl), params: {
      field_observation: {
        vinegar_fizz: "none",
        hcl_powder_fizz: "powdered_only",
        specific_gravity: "2.85",
        mohs_hardness: "3.5"
      }
    }
    assert_redirected_to sample_path(dolomitic_marl)
    carb = dolomitic_marl.reload.carbonate_constraints(marl_oxides)
    assert_equal true, carb[:calcite_free]
    assert_equal false, carb[:dolomite_free]

    norm = Chemistry::NormativeMineralogyService.call(marl_oxides, material_category: "wild_clay", **carb)
    mineral_keys = norm.minerals.map { |m| m[:key] }
    assert_includes mineral_keys, "dolomite"
    assert_not_includes mineral_keys, "calcite"

    # Verify Gem-to-Gangue translator renders on /samples/:id
    get sample_path(dolomitic_marl)
    assert_response :success
    assert_select "[data-prospecting-translator]", minimum: 1
    assert_includes response.body, "Gem-to-Gangue Field Guide"
    assert_includes response.body, "Cull hexagonal beryl"

    # Verify hand-specimen hazard screener rules (heavy spar SG, toxic scarlet streak, uranyl UV, Mohs >= 7.5, spodumene, coarse granite mesh)
    rock = UserSample.create!(title: "Mystery Mine Dump Cobble", material_category: :crushed_rock)
    rock.field_observations.create!(
      vinegar_fizz: :vigorous,
      hcl_powder_fizz: "cold_intact",
      specific_gravity: 4.32,
      mohs_hardness: 3.0,
      streak_color: "scarlet_orange_toxic",
      uv_fluorescence: "chartreuse_uranyl",
      cleavage_habit: "splintery_spodumene",
      rock_texture: "phaneritic_coarse",
      target_mesh_size: 80
    )
    hazards = Chemistry::HazardScreenerService.call(user_sample: rock)
    codes = hazards.alerts.map { |a| a[:code] }
    assert hazards.danger?
    assert hazards.food_safe_caution?
    assert_includes codes, "heavy_spar_specific_gravity"
    assert_includes codes, "toxic_sulfide_chromate_streak"
    assert_includes codes, "uv_uranyl_norm"
    assert_includes codes, "alpha_beta_spodumene_calcine"
    assert_includes codes, "coarse_quartz_dissolution_lag"
  end

  test "Track 7C: Cone 04 & Cone 12 blends, +100% Bentonite & Rutile/Wild colorant additions, CAS/KAS Eutectic Guide, and Stokes' Law Levigation Simulator" do
    post import_methodology_crm_path("usgs_gsp_2")
    granodiorite = UserSample.order(:id).last

    # KAS 985 °C viscosity paradox detected on high-alkali/low-CaO granitic rock
    feldspar_ox = Chemistry::StockMaterialsCatalog.find("custer_feldspar").oxides
    eg_spar = Chemistry::EutecticGuideService.call(feldspar_ox, material_category: "crushed_rock")
    assert_equal :kas_viscosity_paradox, eg_spar.regime_key
    assert_operator eg_spar.recommended_whiting_pct, :>=, 15

    # Single-stone cotectic detected on Columbia River Basalt
    bcr2_ox = Chemistry::CertifiedReferenceMaterials.find("usgs_bcr_2").oxides
    eg_basalt = Chemistry::EutecticGuideService.call(bcr2_ox, material_category: "crushed_rock")
    assert_equal :single_stone_cotectic, eg_basalt.regime_key
    assert_equal true, eg_basalt.solo_glaze_viable

    # Vivianite / Bone-Ash phosphate Song Jun Rayleigh-blue immiscibility signal
    jun_ox = { "SiO2" => 66.0, "Al2O3" => 10.0, "Fe2O3" => 1.8, "CaO" => 14.0, "MgO" => 2.0, "K2O" => 3.5, "P2O5" => 1.7, "LOI" => 1.0 }
    eg_jun = Chemistry::EutecticGuideService.call(jun_ox, material_category: "crushed_rock")
    assert_includes eg_jun.immiscibility_signal.to_s, "Song Jun"

    # Stokes' Law Levigation Simulator enriches Al2O3 and drops SiO2 on sandy clay
    sandy_clay_ox = {
      "SiO2" => 69.0, "Al2O3" => 14.5, "Fe2O3" => 4.2, "CaO" => 1.2,
      "MgO" => 1.0, "Na2O" => 1.1, "K2O" => 2.2, "TiO2" => 0.7, "LOI" => 6.1
    }
    lev = Chemistry::LevigationSimulatorService.call(sandy_clay_ox, material_category: "wild_clay")
    assert_not_nil lev
    assert_operator lev.al2o3_delta_wt_pct, :>, 0.0
    assert_operator lev.sio2_delta_wt_pct, :<, 0.0
    assert_operator lev.coarse_sand_oxides["SiO2"], :>, 75.0

    # Cone 12 Wood-Fire & Cone 04 Earthenware + +100% Bentonite (2%) & Rutile (4%) additions in BlendRecipeBuilder + Controller + Print Sheet
    bentonite = Chemistry::StockMaterialsCatalog.find("bentonite")
    rutile = Chemistry::StockMaterialsCatalog.find("rutile")
    whiting = Chemistry::StockMaterialsCatalog.find("whiting")

    cone12_blend = Chemistry::BlendRecipeBuilder.call(
      samples: [ granodiorite, whiting ],
      target_cone: "12",
      surface: "gloss",
      atmosphere: "reduction",
      additions: [
        { sample: bentonite, percentage: 2.0 },
        { sample: rutile, percentage: 4.0 }
      ]
    )
    assert_equal "12", cone12_blend.target_cone
    assert_equal 2, cone12_blend.optimal.additions.size
    assert_operator cone12_blend.optimal.oxides["TiO2"], :>, 2.5

    gc_export = Chemistry::BlendRecipeBuilder.to_glazecalc_export(cone12_blend)
    recipe_mats = gc_export.dig("records", "recipes", 0, "materials")
    assert recipe_mats.any? { |m| m["name"].include?("Bentonite") && m["isAddition"] == true }
    assert recipe_mats.any? { |m| m["name"].include?("Rutile") && m["amount"] == 4.0 }

    cone04_blend = Chemistry::BlendRecipeBuilder.call(
      samples: [ granodiorite, Chemistry::StockMaterialsCatalog.find("ferro_frit_3134") ],
      target_cone: "04",
      surface: "gloss"
    )
    assert_equal "04", cone04_blend.target_cone

    get print_blend_sheet_path, params: {
      sample_ids: [ granodiorite.id ],
      stock_keys: [ "whiting" ],
      target_cone: "12",
      surface: "gloss",
      suspender_pct: "2.0",
      colorant_key: "rutile",
      colorant_pct: "4.0"
    }
    assert_response :success
    assert_includes response.body, "+100% Addition"
    assert_includes response.body, "+ Rutile (TiO2)"
    assert_includes response.body, "+200.0 g" # 4% of 5000g bucket!
  end
end
