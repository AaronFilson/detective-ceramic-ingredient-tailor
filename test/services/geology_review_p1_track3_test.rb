# frozen_string_literal: true

require "test_helper"

class GeologyReviewP1Track3Test < ActiveSupport::TestCase
  test "WeatheringIndicesService computes exact CIA, PIA, ICV, WIP, CaO* cap, A-CN-K, and IUGS 15-field TAS" do
    # 1. Pure stoichiometric Kaolinite: Al2Si2O5(OH)4 -> CIA = 100.0, A = 100%
    kaolin = Chemistry::WeatheringIndicesService.call(
      "SiO2" => 46.55, "Al2O3" => 39.50, "Fe2O3" => 0.0, "CaO" => 0.0,
      "MgO" => 0.0, "Na2O" => 0.0, "K2O" => 0.0, "TiO2" => 0.0,
      "P2O5" => 0.0, "MnO" => 0.0, "LOI" => 13.95
    )
    assert_in_delta 100.0, kaolin.cia, 0.05
    assert_in_delta 100.0, kaolin.a_cn_k[:a], 0.05
    assert_includes kaolin.weathering_regime, "Kaolinitic"

    # 2. Fresh Columbia River Basalt (low LOI = 0.7%): preserves calcic plagioclase CaO -> CIA ~ 39-44, TAS = Basalt / Gabbro
    basalt = Chemistry::WeatheringIndicesService.call(
      "SiO2" => 50.5, "Al2O3" => 14.2, "Fe2O3" => 12.8, "CaO" => 9.4,
      "MgO" => 6.1, "Na2O" => 2.7, "K2O" => 1.0, "TiO2" => 2.1,
      "P2O5" => 0.3, "MnO" => 0.2, "LOI" => 0.7
    )
    assert_equal false, basalt.carbonate_capped
    assert_operator basalt.cia, :>=, 35.0
    assert_operator basalt.cia, :<=, 46.0
    assert_operator basalt.icv, :>, 1.5
    assert_equal "Basalt", basalt.tas_volcanic_name
    assert_equal "Gabbro", basalt.tas_plutonic_name
    assert_equal "Subalkaline", basalt.tas_alkaline_series

    # 3. Fresh Granite: CIA ~ 50-53, TAS = Rhyolite / Granite
    granite = Chemistry::WeatheringIndicesService.call(
      "SiO2" => 72.5, "Al2O3" => 14.2, "Fe2O3" => 2.1, "CaO" => 1.6,
      "MgO" => 0.5, "Na2O" => 3.8, "K2O" => 4.6, "TiO2" => 0.3,
      "P2O5" => 0.08, "MnO" => 0.04, "LOI" => 0.28
    )
    assert_in_delta 51.0, granite.cia, 2.5
    assert_equal "Rhyolite", granite.tas_volcanic_name
    assert_equal "Granite", granite.tas_plutonic_name

    # 4. Calcareous Marl (14% CaO, 16% LOI): triggers McLennan (1993) CaO* <= Na2O cap so calcite doesn't depress CIA
    marl = Chemistry::WeatheringIndicesService.call(
      "SiO2" => 45.0, "Al2O3" => 13.5, "Fe2O3" => 4.5, "CaO" => 14.0,
      "MgO" => 2.5, "Na2O" => 1.0, "K2O" => 2.5, "TiO2" => 0.7,
      "P2O5" => 0.2, "MnO" => 0.1, "LOI" => 16.0
    )
    assert_equal true, marl.carbonate_capped
    assert_operator marl.cia, :>, 68.0

    # 5. Alkaline Phonolite
    phonolite = Chemistry::WeatheringIndicesService.call(
      "SiO2" => 55.5, "Al2O3" => 20.5, "Fe2O3" => 3.5, "CaO" => 1.8,
      "MgO" => 0.6, "Na2O" => 10.2, "K2O" => 5.4, "TiO2" => 0.4,
      "P2O5" => 0.1, "MnO" => 0.2, "LOI" => 1.8
    )
    assert_equal "Phonolite", phonolite.tas_volcanic_name
    assert_equal "Alkaline", phonolite.tas_alkaline_series
  end

  test "NormativeMineralogyService solves rational clay (MINSQ) and mutually exclusive CIPW Quartz vs Olivine norms" do
    # 1. Siliceous stoneware clay -> high free quartz + phyllosilicates
    sandy_clay = Chemistry::NormativeMineralogyService.call(
      {
        "SiO2" => 73.0, "Al2O3" => 15.0, "Fe2O3" => 2.5, "CaO" => 0.4,
        "MgO" => 0.6, "Na2O" => 0.4, "K2O" => 2.0, "TiO2" => 0.8,
        "P2O5" => 0.05, "MnO" => 0.05, "LOI" => 5.2
      },
      material_category: "wild_clay"
    )
    assert_equal :rational_clay, sandy_clay.mode
    assert_operator sandy_clay.free_quartz_pct, :>=, 40.0
    assert_operator sandy_clay.total_phyllosilicates_pct, :>=, 30.0
    assert_equal :high, sandy_clay.dunting_risk

    # 2. Silica-oversaturated Granite (crushed_rock, low LOI) -> Quartz + Feldspars, ZERO Olivine
    granite_norm = Chemistry::NormativeMineralogyService.call(
      {
        "SiO2" => 73.0, "Al2O3" => 14.0, "Fe2O3" => 2.0, "CaO" => 1.5,
        "MgO" => 0.5, "Na2O" => 3.7, "K2O" => 4.6, "TiO2" => 0.3,
        "P2O5" => 0.08, "MnO" => 0.04, "LOI" => 0.28
      },
      material_category: "crushed_rock"
    )
    assert_equal :cipw_igneous, granite_norm.mode
    assert_operator granite_norm.free_quartz_pct, :>, 25.0
    assert_operator granite_norm.total_feldspars_pct, :>, 55.0
    assert_nil granite_norm.minerals.find { |m| m[:key] == "olivine" }

    # 3. Silica-undersaturated Olivine Basalt / Picrite -> Olivine present, ZERO Quartz
    picrite_norm = Chemistry::NormativeMineralogyService.call(
      {
        "SiO2" => 43.5, "Al2O3" => 11.5, "Fe2O3" => 13.0, "CaO" => 9.5,
        "MgO" => 17.5, "Na2O" => 1.8, "K2O" => 0.5, "TiO2" => 1.8,
        "P2O5" => 0.2, "MnO" => 0.2, "LOI" => 0.5
      },
      material_category: "crushed_rock"
    )
    assert_equal :cipw_igneous, picrite_norm.mode
    assert_equal 0.0, picrite_norm.free_quartz_pct
    olivine = picrite_norm.minerals.find { |m| m[:key] == "olivine" }
    assert_not_nil olivine
    assert_operator olivine[:percent], :>, 10.0
  end

  test "Atmosphere-aware UmfCalculator and BlendRecipeBuilder partition 80% Fe2O3 into divalent FeO RO flux in reduction" do
    albany_oxides = {
      "SiO2" => 57.5, "Al2O3" => 14.5, "Fe2O3" => 10.5, "CaO" => 5.8,
      "MgO" => 2.8, "Na2O" => 1.2, "K2O" => 3.2, "TiO2" => 0.8,
      "P2O5" => 0.2, "MnO" => 0.2, "LOI" => 3.3
    }

    ox_umf = Chemistry::UmfCalculator.call(albany_oxides)
    red_umf = Chemistry::UmfCalculator.call(albany_oxides, atmosphere: "reduction")

    assert_not ox_umf["fluxes"].key?("FeO")
    assert_nil ox_umf["atmosphere"]

    assert_equal "reduction", red_umf["atmosphere"]
    assert_operator red_umf.dig("fluxes", "FeO"), :>, 0.25
    assert_operator red_umf["ro_total"], :>, ox_umf["ro_total"]
    # Because FeO enters the RO denominator, SiO2, Al2O3, and equivalent_weight all drop significantly!
    assert_operator red_umf.dig("glass_formers", "SiO2"), :<, ox_umf.dig("glass_formers", "SiO2") * 0.80
    assert_operator red_umf["equivalent_weight"], :<, ox_umf["equivalent_weight"] * 0.80

    slip = UserSample.create!(title: "Tenmoku Basalt Slip", material_category: :crushed_rock)
    slip.assay_results.create!(source_type: :verified_lab_xrf, confidence_score: 0.98, oxides: albany_oxides)
    feldspar = Chemistry::StockMaterialsCatalog.find("custer_feldspar")

    blend_red = Chemistry::BlendRecipeBuilder.call(
      samples: [ slip, feldspar ],
      target_cone: "10",
      surface: "gloss",
      atmosphere: "reduction"
    )
    assert blend_red.reduction?
    export = Chemistry::BlendRecipeBuilder.to_glazecalc_export(blend_red)
    notes = export.dig("records", "recipes", 0, "notes").to_s
    assert_includes notes, "Reduction: 80% FeO RO Flux"
    assert_includes notes, "FeO"
  end

  test "HazardScreenerService flags Be, asbestiform minerals, U/Th Bq/g, ED-XRF line overlaps, normative quartz, and suppresses wood_ash bedrock false alarms" do
    # 1. Pegmatite with Be = 22 ppm, U = 81 ppm, Th = 246 ppm (A_eq = 1.0 + 1.0 = 2.00 Bq/g), and tremolite/beryl
    peg_sample = UserSample.create!(title: "Beryl-Tremolite Pegmatite", material_category: :crushed_rock, latitude: 47.5, longitude: -120.5)
    peg_assay = peg_sample.assay_results.create!(
      source_type: :verified_lab_icpms,
      confidence_score: 0.98,
      oxides: {
        "SiO2" => 75.5, "Al2O3" => 13.0, "Fe2O3" => 0.8, "CaO" => 0.6,
        "MgO" => 0.3, "Na2O" => 3.5, "K2O" => 4.2, "TiO2" => 0.1,
        "P2O5" => 0.2, "MnO" => 0.1, "LOI" => 1.7
      },
      trace_elements_ppm: { "Be" => 22.0, "U" => 81.0, "Th" => 246.0 }
    )
    rep = Chemistry::HazardScreenerService.call(
      assay_result: peg_assay,
      user_sample: peg_sample,
      nearby_minerals: [ { name: "Old Talc Pit", minerals: [ "tremolite", "chrysotile" ] } ]
    )
    codes = rep.alerts.map { |a| a[:code] }
    assert_includes codes, "beryllium_toxicity"
    assert_includes codes, "asbestiform_minerals"
    assert_includes codes, "radioactive_minerals"
    rad_alert = rep.alerts.find { |a| a[:code] == "radioactive_minerals" }
    assert_includes rad_alert[:detail], "2.00 Bq/g"

    # 2. Handheld pXRF CSV with Pb Lα / As Kα and Ba Lα / Ti Kα line overlaps
    pxrf_csv = <<~CSV
      Sample,Si (%),Al (%),Fe (%),Ca (%),K (%),Ti (%),Pb (ppm),As (ppm),Ba (ppm)
      PX-OVERLAP,28.5,9.2,3.1,1.8,2.4,0.65,95,38,1600
    CSV
    px_res = Lab::PxrfCsvImporter.call(user_sample: peg_sample, csv_file: pxrf_csv)
    assert px_res.success?, px_res.errors.inspect
    px_codes = px_res.hazard_report.alerts.map { |a| a[:code] }
    assert_includes px_codes, "pxrf_spectral_overlap"
    assert px_res.assay_result.reasoning_log.any? { |l| l.include?("Pb Lα") && l.include?("Ba Lα") }

    # 3. Nearby 5 km Barite mine in DB does NOT trigger barium_toxicity on botanical wood_ash OR verified clean lab assay
    MineralOccurrence.create!(
      source: "usgs_mrds",
      external_id: "MRDS-BARITE-1",
      name: "Valley Barite Vein",
      commodities: [ "Barite" ],
      minerals: [ "Barite" ],
      latitude: 47.505,
      longitude: -120.505
    )
    ash_sample = UserSample.create!(title: "Apple Wood Ash", material_category: :wood_ash, latitude: 47.5, longitude: -120.5)
    ash_assay = ash_sample.assay_results.create!(
      source_type: :spatial_heuristic_estimate,
      confidence_score: 0.50,
      oxides: {
        "SiO2" => 12.0, "Al2O3" => 2.5, "Fe2O3" => 1.2, "CaO" => 38.0,
        "MgO" => 6.0, "Na2O" => 1.3, "K2O" => 9.0, "TiO2" => 0.2,
        "P2O5" => 3.8, "MnO" => 1.0, "LOI" => 25.0
      }
    )
    ash_rep = Chemistry::HazardScreenerService.call(assay_result: ash_assay, user_sample: ash_sample)
    assert_not_includes ash_rep.alerts.map { |a| a[:code] }, "barium_toxicity"

    clean_clay = UserSample.create!(title: "Clean Verified Clay", material_category: :wild_clay, latitude: 47.5, longitude: -120.5)
    clean_lab = clean_clay.assay_results.create!(
      source_type: :verified_lab_icpms,
      confidence_score: 0.98,
      oxides: {
        "SiO2" => 76.0, "Al2O3" => 12.5, "Fe2O3" => 2.0, "CaO" => 0.5,
        "MgO" => 0.6, "Na2O" => 0.4, "K2O" => 1.8, "TiO2" => 0.7,
        "P2O5" => 0.05, "MnO" => 0.05, "LOI" => 5.4
      },
      trace_elements_ppm: { "Ba" => 180.0 }
    )
    clean_rep = Chemistry::HazardScreenerService.call(assay_result: clean_lab, user_sample: clean_clay)
    assert_not_includes clean_rep.alerts.map { |a| a[:code] }, "barium_toxicity"
    assert_includes clean_rep.alerts.map { |a| a[:code] }, "normative_high_quartz"
  end

  test "Renders inline SVG A-CN-K, IUGS TAS, Winkler texture, normative mineralogy, and Cone 10 reduction preview" do
    soil = SoilProfile.create!(
      source: "usda_ssurgo",
      mukey: "998877",
      map_unit_name: "Kitsap silt loam",
      component_name: "Kitsap",
      max_clay_pct: 34.0,
      latitude: 47.25,
      longitude: -122.44,
      horizons: [
        { "hzname" => "A", "top_cm" => 0, "bottom_cm" => 20, "clay_pct" => 18.0, "silt_pct" => 52.0, "sand_pct" => 30.0 },
        { "hzname" => "Bt", "top_cm" => 20, "bottom_cm" => 75, "clay_pct" => 34.0, "silt_pct" => 44.0, "sand_pct" => 22.0 }
      ]
    )
    sample = UserSample.create!(
      title: "Kitsap Stoneware Clay",
      material_category: :wild_clay,
      latitude: 47.25,
      longitude: -122.44,
      soil_profile: soil
    )
    assay = sample.assay_results.create!(
      source_type: :spatial_heuristic_estimate,
      confidence_score: 0.74,
      oxides: {
        "SiO2" => 60.5, "Al2O3" => 18.5, "Fe2O3" => 5.8, "CaO" => 2.0,
        "MgO" => 1.8, "Na2O" => 1.4, "K2O" => 2.6, "TiO2" => 0.8,
        "P2O5" => 0.1, "MnO" => 0.1, "LOI" => 6.4
      },
      umf_formula: Chemistry::UmfCalculator.call(
        "SiO2" => 60.5, "Al2O3" => 18.5, "Fe2O3" => 5.8, "CaO" => 2.0,
        "MgO" => 1.8, "Na2O" => 1.4, "K2O" => 2.6, "TiO2" => 0.8,
        "P2O5" => 0.1, "MnO" => 0.1, "LOI" => 6.4
      )
    )

    html = ApplicationController.render(
      partial: "samples/assay_estimate_panel",
      locals: { sample: sample, assay_result: assay }
    )
    assert_includes html, "data-petrology-diagnostics"
    assert_includes html, "data-acnk-chart"
    assert_includes html, "data-tas-chart"
    assert_includes html, "data-winkler-chart"
    assert_includes html, "Winkler Zone I"
    assert_includes html, "data-normative-mineralogy"
    assert_includes html, "data-reduction-umf-preview"
    assert_includes html, "CIA (Nesbitt-Young)"
  end
end
