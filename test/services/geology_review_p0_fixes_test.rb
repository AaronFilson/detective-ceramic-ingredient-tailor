# frozen_string_literal: true

require "test_helper"
require "stringio"

class GeologyReviewP0FixesTest < ActiveSupport::TestCase
  include SamplesHelper
  include BlendsHelper

  setup do
    @sample = UserSample.create!(
      title: "Columbia River Basalt & Tephra Benchmark",
      material_category: :crushed_rock,
      latitude: 46.7324,
      longitude: -117.1817
    )
  end

  test "Bug 1.1: FeOT + Fe2O3 and Fe2O3* + FeO never double-count iron across lab and bulk CSV importers" do
    # Reported FeOT = 8.00 wt% (equivalent to 8.8904 wt% Fe2O3T) alongside ferric Fe2O3 = 2.50 wt%
    lab_csv = <<~CSV
      Sample,SiO2,Al2O3,Fe2O3,FeOT,CaO,MgO,Na2O,K2O,TiO2,P2O5,MnO,LOI
      CRB-1,51.20,14.10,2.50,8.00,9.20,5.60,2.80,1.10,1.70,0.25,0.18,0.48
    CSV

    lab_res = Lab::VerifiedAssayImporter.call(
      user_sample: @sample,
      source_type: :verified_lab_xrf,
      csv_file: lab_csv
    )
    assert lab_res.success?, lab_res.errors.inspect
    # Expected total Fe2O3 = 8.8904 / 95.5004 * 100 = 9.31% (NOT (2.50 + 8.8904) / 98.0004 * 100 = 11.62%)
    assert_in_delta 9.31, lab_res.assay_result.oxides["Fe2O3"], 0.10

    # GEOROC / EarthChem asterisk total-iron convention: Fe2O3* + FeO
    earthchem_csv = <<~CSV
      IGSN,Sample_ID,Latitude,Longitude,Rock_Name,SiO2,Al2O3,Fe2O3*,FeO,CaO,MgO,Na2O,K2O,TiO2,P2O5,MnO,LOI
      IGSN-CRB-001,S-1,46.73,-117.18,basalt,51.20,14.10,8.89,5.75,9.20,5.60,2.80,1.10,1.70,0.25,0.18,0.48
    CSV

    ec_res = Ingestion::EarthchemCsvImporter.new(StringIO.new(earthchem_csv)).call
    assert_equal 1, ec_res.created
    ec_assay = ReferenceAssay.find_by!(source: "earthchem", external_id: "IGSN-CRB-001")
    # Uses Fe2O3* = 8.89 / 95.50 * 100 = 9.31% rather than 8.89 + 5.75*1.1113 = 15.28
    assert_in_delta 9.31, ec_assay.oxides["Fe2O3"], 0.10

    # Classical wet-chemical ferric Fe2O3 + ferrous FeO still sums stoichiometrically
    wet_chem_csv = <<~CSV
      IGSN,Latitude,Longitude,Rock_Name,SiO2,Al2O3,Fe2O3,FeO,CaO,MgO,Na2O,K2O,TiO2,P2O5,MnO,LOI
      IGSN-CRB-002,46.74,-117.19,basalt,51.20,14.10,2.50,5.75,9.20,5.60,2.80,1.10,1.70,0.25,0.18,0.48
    CSV
    Ingestion::EarthchemCsvImporter.new(StringIO.new(wet_chem_csv)).call
    wet_assay = ReferenceAssay.find_by!(source: "earthchem", external_id: "IGSN-CRB-002")
    assert_in_delta ec_assay.oxides["Fe2O3"], wet_assay.oxides["Fe2O3"], 0.05

    # pXRF oxide mode with both FeOT and Fe2O3
    pxrf_ox_csv = <<~CSV
      Sample,SiO2 (%),Al2O3 (%),Fe2O3 (%),FeOT (%),CaO (%),MgO (%),Na2O (%),K2O (%)
      PX-CRB,52.0,14.5,2.4,8.0,9.5,5.8,2.9,1.2
    CSV
    px_res = Lab::PxrfCsvImporter.call(user_sample: @sample, csv_file: pxrf_ox_csv)
    assert px_res.success?, px_res.errors.inspect
    assert_operator px_res.assay_result.oxides["Fe2O3"], :<, 10.0
  end

  test "Bug 1.2: CoeCalculator and blend exports report linear COE in x10^-6 /°C (ppm/°C)" do
    clay = UserSample.create!(title: "Stoneware Clay", material_category: :wild_clay)
    clay.assay_results.create!(
      source_type: :verified_lab_xrf,
      confidence_score: 0.98,
      oxides: {
        "SiO2" => 64.0, "Al2O3" => 19.0, "Fe2O3" => 3.5, "CaO" => 1.5,
        "MgO" => 1.2, "Na2O" => 1.0, "K2O" => 2.8, "TiO2" => 0.8,
        "P2O5" => 0.1, "MnO" => 0.1, "LOI" => 6.0
      }
    )
    ash = UserSample.create!(title: "Orchard Wood Ash", material_category: :wood_ash)
    ash.assay_results.create!(
      source_type: :verified_lab_xrf,
      confidence_score: 0.98,
      oxides: {
        "SiO2" => 14.0, "Al2O3" => 3.0, "Fe2O3" => 1.5, "CaO" => 39.0,
        "MgO" => 6.0, "Na2O" => 1.2, "K2O" => 8.5, "TiO2" => 0.2,
        "P2O5" => 3.5, "MnO" => 0.6, "LOI" => 22.5
      }
    )

    blend = Chemistry::BlendRecipeBuilder.call(samples: [ clay, ash ], target_cone: "10", surface: "gloss")
    bundle = Chemistry::BlendRecipeBuilder.to_glazecalc_export(blend)
    recipe_notes = bundle.dig("records", "recipes", 0, "notes").to_s
    assert_includes recipe_notes, "x10^-6/C"
    assert_not_includes recipe_notes, "x10^-7"
    assert_includes simplex_candidate_coe_summary(blend.optimal), "×10⁻⁶ /°C"
  end

  test "Bug 1.3: ObservationModifierService preserves weighted_median, dampens marl CaO on no fizz, and leaves basalt CaO intact" do
    # 1. IDW/lab weighted_median (24.5% Al2O3) differs strongly from unweighted regional median (15.0% Al2O3)
    weighted_ranges = {
      "SiO2"  => { "min" => 48.0, "q1" => 52.0, "median" => 64.0, "weighted_median" => 54.0, "q3" => 66.0, "max" => 70.0 },
      "Al2O3" => { "min" => 12.0, "q1" => 14.0, "median" => 15.0, "weighted_median" => 24.5, "q3" => 25.5, "max" => 28.0 },
      "Fe2O3" => { "min" => 2.0,  "q1" => 3.0,  "median" => 5.0,  "weighted_median" => 4.5,  "q3" => 6.0,  "max" => 8.0 },
      "CaO"   => { "min" => 0.5,  "q1" => 1.0,  "median" => 2.0,  "weighted_median" => 1.5,  "q3" => 3.0,  "max" => 5.0 },
      "MgO"   => { "min" => 0.5,  "q1" => 1.0,  "median" => 2.0,  "weighted_median" => 1.5,  "q3" => 2.5,  "max" => 4.0 },
      "Na2O"  => { "min" => 0.5,  "q1" => 0.8,  "median" => 1.5,  "weighted_median" => 1.0,  "q3" => 2.0,  "max" => 3.0 },
      "K2O"   => { "min" => 1.0,  "q1" => 1.8,  "median" => 2.5,  "weighted_median" => 2.5,  "q3" => 3.2,  "max" => 4.0 },
      "TiO2"  => { "min" => 0.4,  "q1" => 0.6,  "median" => 0.8,  "weighted_median" => 0.8,  "q3" => 1.0,  "max" => 1.3 },
      "P2O5"  => { "min" => 0.05, "q1" => 0.08, "median" => 0.1,  "weighted_median" => 0.1,  "q3" => 0.15, "max" => 0.3 },
      "MnO"   => { "min" => 0.02, "q1" => 0.05, "median" => 0.1,  "weighted_median" => 0.1,  "q3" => 0.15, "max" => 0.3 },
      "LOI"   => { "min" => 5.0,  "q1" => 6.5,  "median" => 7.0,  "weighted_median" => 9.5,  "q3" => 10.5, "max" => 12.0 }
    }

    obs = @sample.field_observations.build(fired_cone: "6", melt_state: :vitrified_tight)
    res = Inference::ObservationModifierService.call(weighted_ranges, obs)
    assert_in_delta 24.5, res.oxides["Al2O3"], 0.3, "Expected IDW weighted_median Al2O3 (24.5%) to be preserved"

    # 2. High-CaO + high-LOI calcareous marl prior with vinegar_fizz: :none dampens free-carbonate CaO & LOI
    marl_ranges = weighted_ranges.deep_dup
    marl_ranges["CaO"] = { "min" => 1.5, "q1" => 3.0, "median" => 10.5, "weighted_median" => 10.5, "q3" => 13.0, "max" => 16.0 }
    marl_ranges["LOI"] = { "min" => 6.0, "q1" => 7.5, "median" => 13.5, "weighted_median" => 13.5, "q3" => 16.0, "max" => 19.0 }
    no_fizz_obs = @sample.field_observations.build(vinegar_fizz: :none)
    marl_res = Inference::ObservationModifierService.call(marl_ranges, no_fizz_obs)
    assert_operator marl_res.oxides["CaO"], :<, 8.0
    assert marl_res.reasoning_log.any? { |l| l.include?("No vinegar effervescence") }

    # 3. Plagioclase-rich basalt (CaO = 9.5%, LOI = 1.2%) does NOT fizz in vinegar and keeps silicate CaO intact
    basalt_ranges = weighted_ranges.deep_dup
    basalt_ranges["CaO"] = { "min" => 7.0, "q1" => 8.5, "median" => 9.5, "weighted_median" => 9.5, "q3" => 10.5, "max" => 12.0 }
    basalt_ranges["LOI"] = { "min" => 0.2, "q1" => 0.6, "median" => 1.2, "weighted_median" => 1.2, "q3" => 1.8, "max" => 2.5 }
    basalt_res = Inference::ObservationModifierService.call(basalt_ranges, no_fizz_obs)
    assert_empty basalt_res.reasoning_log
  end

  test "Bug 1.4: Clay-activity CEC normalizes by clay fraction & organic carbon, and SoilGrids classifies Sandy Clay" do
    # 20% smectite clay in sandy matrix: bulk CEC = 18.0 cmol(+)/kg, OC = 4.0 g/kg -> mineral CEC = 17.0 -> 85 cmol(+)/kg clay (Smectitic!)
    sandy_bentonite = SoilProfile.new(
      source: "isric_soilgrids",
      mukey: "sg:bentonite",
      max_clay_pct: 20.0,
      cec: 18.0,
      organic_carbon: 4.0,
      horizons: [ { "hzname" => "Bt", "clay_pct" => 20.0, "cec_cmol_kg" => 18.0, "soc_g_kg" => 4.0 } ]
    )
    hint_smectite = soil_clay_activity_hint(sandy_bentonite)
    assert_includes hint_smectite[:label], "Smectitic"
    assert_operator hint_smectite[:cec_clay_ratio], :>, 0.60

    # 35% kaolinite clay in humic A-horizon: bulk CEC = 16.0 cmol(+)/kg, OC = 36.0 g/kg -> mineral CEC = 7.0 -> 20 cmol(+)/kg clay (Kaolinitic!)
    humic_kaolin = SoilProfile.new(
      source: "isric_soilgrids",
      mukey: "sg:kaolin",
      max_clay_pct: 35.0,
      cec: 16.0,
      organic_carbon: 36.0,
      horizons: [ { "hzname" => "A", "clay_pct" => 35.0, "cec_cmol_kg" => 16.0, "soc_g_kg" => 36.0 } ]
    )
    hint_kaolin = soil_clay_activity_hint(humic_kaolin)
    assert_equal "Kaolinitic", hint_kaolin[:label]
    assert_operator hint_kaolin[:cec_clay_ratio], :<, 0.24

    # USDA Soil Survey Manual: 37% clay, 50% sand, 13% silt => Sandy Clay (not Sandy Clay Loam)
    assert_equal "Sandy Clay", Clients::IsricSoilgridsClient.classify_texture(37.0, 13.0, 50.0)
  end

  test "Bug 1.5: UsgsDs801Importer reconstructs SiO2 from Amorphous volcanic glass and accounts for Pyrite & C_Org LOI" do
    ds801_csv = <<~CSV
      Lab_ID,SiteID,Horizon,Latitude,Longitude,Al_pct,Fe_pct,Ca_pct,Mg_pct,Na_pct,K_pct,Ti_pct,P_pct,Mn_ppm,C_Org,Quartz,Plagioclase,Amorphous,Pyrite
      DS801-TEPHRA-1,WA-101,C,46.20,-122.18,8.40,4.20,2.80,1.10,2.10,1.40,0.52,0.09,780,1.50,8.0,22.0,55.0,3.0
    CSV

    res = Ingestion::UsgsDs801Importer.new(StringIO.new(ds801_csv)).call
    assert_equal 1, res.created, res.errors.inspect
    assay = ReferenceAssay.find_by!(source: "usgs_ds801", external_id: "DS801-TEPHRA-1")
    assert_equal true, assay.raw_metadata["sio2_estimated"]
    # With 55% amorphous volcanic glass (~56% SiO2) + 22% plagioclase + 8% quartz, SiO2 should reconstruct near ~55-62%
    assert_operator assay.oxides["SiO2"], :>, 50.0
    assert_operator assay.oxides["LOI"], :>, 6.0
  end

  test "Bug 1.6: Negative gravimetric LOI (-2.5%..0.0%) from mafic FeO oxidation is accepted and logged" do
    pxrf_csv = <<~CSV
      Sample,Si (%),Al (%),Fe (%),Ca (%),Mg (%),Na (%),K (%),Ti (%)
      CRB-FRESH,24.1,7.4,8.6,6.8,3.6,2.0,0.9,1.1
    CSV

    # 100.00 g dry -> 100.70 g fired (+0.70% mass gain = -0.70% apparent LOI from 2FeO + 1/2 O2 -> Fe2O3)
    res = Lab::PxrfCsvImporter.call(
      user_sample: @sample,
      csv_file: pxrf_csv,
      dry_weight_g: 100.0,
      fired_weight_g: 100.70
    )
    assert res.success?, res.errors.inspect
    assert_in_delta(-0.70, res.measured_loi_pct, 0.01)
    assert_equal 0.0, res.assay_result.oxides["LOI"]
    assert_in_delta 100.0, res.assay_result.oxides.values.sum, 0.01
    assert res.assay_result.reasoning_log.any? { |l| l.include?("-0.70%") && l.include?("Lechler & Desilets") }

    # VerifiedAssayImporter accepts negative LOI in CSV and manual form
    manual_res = Lab::VerifiedAssayImporter.call(
      user_sample: @sample,
      source_type: :verified_lab_xrf,
      oxides: {
        "SiO2" => "50.8", "Al2O3" => "14.2", "Fe2O3" => "12.4", "CaO" => "9.6",
        "MgO" => "6.1", "Na2O" => "2.7", "K2O" => "0.9", "TiO2" => "1.8",
        "P2O5" => "0.25", "MnO" => "0.19", "LOI" => "-0.65"
      }
    )
    assert manual_res.success?, manual_res.errors.inspect
    assert_equal 0.0, manual_res.assay_result.oxides["LOI"]
    assert manual_res.assay_result.reasoning_log.any? { |l| l.include?("-0.65%") }
  end

  test "Bug 1.7: Bare Mn/P ppm, volatile water non-double-count, ICP-MS traces, MRDS Stone filter, GEOROC midpoint & IGSN" do
    # 1 & 2: Bare Mn=85 & P=90 (ppm alongside wt% major oxides) + H2O+ / H2O- / H2O_tot / CO2 non-double-counting
    georoc_csv = <<~CSV
      Sample_Name,IGSN,Latitude_Min,Latitude_Max,Longitude_Min,Longitude_Max,Rock_Name,SiO2,Al2O3,Fe2O3T,CaO,MgO,Na2O,K2O,TiO2,Mn,P,H2O+,H2O-,H2O_tot,CO2
      1,IGSN-GEO-999,45.0,46.0,-122.0,-121.0,dacite,64.5,16.2,4.8,4.2,1.9,3.8,2.4,0.6,85,90,1.4,0.5,1.9,0.6
    CSV

    gr_res = Ingestion::GeorocCsvImporter.new(StringIO.new(georoc_csv)).call
    assert_equal 1, gr_res.created, gr_res.errors.inspect
    gr_assay = ReferenceAssay.find_by!(source: "georoc", external_id: "IGSN-GEO-999")
    # Midpoint of [45..46, -122..-121] rather than SW corner (45.0, -122.0)
    assert_in_delta 45.5, gr_assay.latitude, 0.001
    assert_in_delta(-121.5, gr_assay.longitude, 0.001)
    # Bare Mn=85 ppm (~0.011% MnO) & P=90 ppm (~0.021% P2O5), NOT 85 wt% Mn!
    assert_operator gr_assay.oxides["MnO"], :<, 0.05
    assert_operator gr_assay.oxides["P2O5"], :<, 0.05
    # LOI = H2O+ (1.4) + CO2 (0.6) = 2.0%, NOT 1.4 + 0.5 + 1.9 + 0.6 = 4.4%
    assert_in_delta 2.0, gr_assay.oxides["LOI"], 0.15

    # 3: VerifiedAssayImporter preserves ICP-MS minor oxides (Li2O, BaO) and trace elements (Li, Rb, Pb, As)
    icpms_csv = <<~CSV
      Analyte Symbol,SiO2,Al2O3,Fe2O3(T),CaO,MgO,Na2O,K2O,TiO2,P2O5,MnO,LOI,Li,Rb,Ba,Pb,As
      Unit Symbol,%,%,%,%,%,%,%,%,%,%,%,ppm,ppm,ppm,ppm,ppm
      PEG-LCT-7,66.2,18.4,0.65,0.45,0.12,4.10,4.80,0.05,0.35,0.12,0.85,3200,890,1400,65,42
    CSV
    icp_res = Lab::VerifiedAssayImporter.call(
      user_sample: @sample,
      source_type: :verified_lab_icpms,
      csv_file: icpms_csv,
      promote_to_reference: true
    )
    assert icp_res.success?, icp_res.errors.inspect
    assert_in_delta (3200 / 10_000.0) * 2.1527, icp_res.assay_result.minor_oxides["Li2O"], 0.02
    assert_in_delta 890.0, icp_res.assay_result.trace_elements_ppm["Rb"], 0.1
    assert_includes icp_res.assay_result.umf_formula["fluxes"].keys, "Li2O"
    assert_in_delta 890.0, icp_res.reference_assay.trace_elements_ppm["Rb"], 0.1

    # 4: UsgsMrdsClient rejects generic "Stone" aggregate quarry reverse-matching "soapstone"/"limestone"
    mrds = Clients::UsgsMrdsClient.new
    stone_quarry = { name: "I-90 Crushed Quarry", commodities: [ "Stone" ], minerals: [], deposit_type: "quarry" }
    talc_mine = { name: "Skagit Talc Mine", commodities: [ "Talc" ], minerals: [ "Steatite" ], deposit_type: "hydrothermal" }
    tokens = %w[soapstone limestone talc feldspar]
    assert_equal 0, mrds.send(:ceramic_relevance_score, stone_quarry, tokens)
    assert_operator mrds.send(:ceramic_relevance_score, talc_mine, tokens), :>=, 1

    # 5: GEOROC production base URL & USDA SSURGO cache source isolation
    assert_equal "https://api.georoc.eu", Clients::GeorocClient::DEFAULT_BASE_URL

    SoilProfile.create!(
      source: "isric_soilgrids",
      mukey: "soilgrids:46.732:-117.182",
      map_unit_name: "ISRIC SoilGrids v2",
      latitude: 46.7324,
      longitude: -117.1817
    )
    ssurgo_client = Clients::UsdaSsurgoClient.new
    assert_nil ssurgo_client.send(:find_cached_profile, 46.7324, -117.1817)
  end
end
