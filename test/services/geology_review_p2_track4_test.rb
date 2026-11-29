# frozen_string_literal: true

require "test_helper"

class GeologyReviewP2Track4Test < ActionDispatch::IntegrationTest
  include SamplesHelper
  include StullChartHelper

  setup do
    StudioSetting.current.complete_onboarding!(studio_name: "Petrography Review Lab", default_fired_cone: "10")
  end

  test "Macrostrat primary survey citations, map scale, and numeric ICS Ma bounds render without polluting lithology_terms" do
    geo_factory = RGeo::Cartesian.preferred_factory(srid: 4326)
    ring = geo_factory.linear_ring([
      geo_factory.point(-120.6, 46.9),
      geo_factory.point(-120.3, 46.9),
      geo_factory.point(-120.3, 47.2),
      geo_factory.point(-120.6, 47.2),
      geo_factory.point(-120.6, 46.9)
    ])

    unit = GeologicUnit.create!(
      macrostrat_id: 884_102,
      name: "Grande Ronde Basalt",
      strat_name: "Columbia River Basalt Group",
      age: "Miocene",
      map_scale: "large",
      b_age_ma: 16.5,
      t_age_ma: 15.6,
      source_id: 142,
      lithology: {
        "raw" => "Major:{tholeiitic basalt}, Minor:{palagonite tuff}",
        "ref_authors" => "Reidel, S. P. & Tolan, T. L.",
        "ref_year" => "2013",
        "ref_title" => "GSA Special Paper 497",
        "b_int_name" => "Burdigalian",
        "t_int_name" => "Langhian",
        "color" => "#5C4B51"
      },
      boundary: geo_factory.polygon(ring)
    )

    assert_equal "16.5–15.6 Ma", unit.chronostratigraphic_age_bounds
    assert_equal "1:24k–1:62.5k (Large-scale)", unit.map_scale_label
    assert_equal "https://macrostrat.org/sift/#/map_object/884102", unit.macrostrat_sift_url
    assert_equal "https://macrostrat.org/sift/#/source/142", unit.macrostrat_source_url
    assert_includes unit.primary_reference_summary, "Reidel, S. P."
    assert_includes unit.primary_reference_summary, "2013"

    # Reference metadata must never leak into extracted rock lithology tokens
    terms = unit.lithology_terms
    assert_includes terms, "tholeiitic basalt"
    assert_not terms.any? { |t| t.include?("reidel") || t.include?("burdigalian") || t.include?("special paper") }

    sample = UserSample.create!(
      title: "Ellensburg Rim Basalt",
      material_category: :crushed_rock,
      latitude: 47.05,
      longitude: -120.45,
      geologic_unit: unit,
      catchment_metadata: { "comid" => "24410982", "area_sq_km" => 118.4 }
    )

    get sample_path(sample)
    assert_response :success
    assert_select "[data-geologic-age-bounds]", text: "16.5–15.6 Ma"
    assert_select "a[href='https://macrostrat.org/sift/#/map_object/884102']", text: /Macrostrat #884102/
    assert_select "a[href='https://macrostrat.org/sift/#/source/142']", text: /Survey Source #142/
    assert_select "[data-upstream-catchment-provenance]", text: /24410982/
  end

  test "USGS MRDS and Mindat mineral occurrences expose clickable provenance URLs, development status, and record quality grades" do
    mrds = MineralOccurrence.create!(
      source: "usgs_mrds",
      external_id: "10048291",
      name: "Mica Peak Pegmatite Quarry",
      latitude: 47.56,
      longitude: -117.12,
      commodities: [ "Feldspar", "Kaolin" ],
      minerals: [ "Microcline", "Albite", "Muscovite" ],
      deposit_type: "Granitic Pegmatite",
      raw_metadata: {
        "dep_id" => "10048291",
        "dev_stat" => "Past Producer",
        "oper_type" => "Surface",
        "score" => "A",
        "url" => "https://mrdata.usgs.gov/mrds/show-mrds.php?dep_id=10048291"
      }
    )

    mindat = MineralOccurrence.create!(
      source: "mindat",
      external_id: "38912",
      name: "Freeman Residual Kaolin Pit",
      latitude: 47.52,
      longitude: -117.18,
      commodities: [ "Clay", "Silica" ],
      minerals: [ "Kaolinite", "Quartz" ],
      raw_metadata: { "mindat_id" => "38912" }
    )

    assert_equal "Past Producer · Surface", mrds.development_status
    assert_equal "Grade A", mrds.mrds_record_grade[:label]
    assert_equal "https://mrdata.usgs.gov/mrds/show-mrds.php?dep_id=10048291", mrds.external_reference_url
    assert_equal "https://www.mindat.org/loc-38912.html", mindat.external_reference_url

    sample = UserSample.create!(
      title: "Spokane Valley Test Pin",
      material_category: :wild_clay,
      latitude: 47.55,
      longitude: -117.15
    )

    get sample_path(sample)
    assert_response :success
    assert_select "[data-mineral-dev-stat]", text: "Past Producer · Surface"
    assert_select "[data-mineral-record-grade]", text: "Grade A"
    assert_select "a[data-mineral-external-link][href='https://mrdata.usgs.gov/mrds/show-mrds.php?dep_id=10048291']", text: /MRDS #10048291/
    assert_select "a[data-mineral-external-link][href='https://www.mindat.org/loc-38912.html']", text: /Mindat #38912/
  end

  test "Spatial Atlas renders IGSN, DOI, citation, analytical method, and Fe2O3(T) labels and preserves provenance on fork" do
    georoc_assay = ReferenceAssay.create!(
      source: "georoc",
      external_id: "IEGRS009X",
      rock_type: "rhyolite",
      latitude: 44.12,
      longitude: -121.78,
      oxides: {
        "SiO2" => 73.4, "Al2O3" => 13.8, "Fe2O3" => 1.9, "CaO" => 1.2,
        "MgO" => 0.3, "Na2O" => 4.4, "K2O" => 4.2, "TiO2" => 0.25,
        "P2O5" => 0.05, "MnO" => 0.05, "LOI" => 0.45
      },
      raw_metadata: {
        "locality" => "Three Sisters Obsidian Flow",
        "igsn" => "IEGRS009X",
        "doi" => "https://doi.org/10.1093/petrology/egab042",
        "citation" => "Hildreth et al. (2021), J. Petrology",
        "analytical_method" => "wd-xrf"
      }
    )

    ds801_assay = ReferenceAssay.create!(
      source: "usgs_ds801",
      external_id: "DS801-WA-101",
      rock_type: "alluvial_clay",
      latitude: 46.85,
      longitude: -122.15,
      oxides: {
        "SiO2" => 61.0, "Al2O3" => 17.5, "Fe2O3" => 6.0, "CaO" => 2.5,
        "MgO" => 2.0, "Na2O" => 2.1, "K2O" => 2.1, "TiO2" => 0.9,
        "P2O5" => 0.2, "MnO" => 0.1, "LOI" => 5.6
      },
      xrd_mineralogy: { "quartz" => 38.0, "kaolinite" => 22.0, "illite" => 18.0 },
      raw_metadata: { "locality" => "Nisqually Floodplain Silt" }
    )

    assert_equal "IEGRS009X", georoc_assay.igsn
    assert_equal "https://app.geosamples.org/sample/igsn/IEGRS009X", georoc_assay.igsn_url
    assert_equal "10.1093/petrology/egab042", georoc_assay.doi
    assert_equal "https://doi.org/10.1093/petrology/egab042", georoc_assay.doi_url
    assert_equal "WD-XRF", georoc_assay.analytical_method_label

    assert_equal "10.3133/ds801", ds801_assay.doi
    assert_equal "4-Acid ICP + Rietveld QXRD", ds801_assay.analytical_method_label

    get atlas_path
    assert_response :success
    assert_select "a[data-atlas-igsn][href='https://app.geosamples.org/sample/igsn/IEGRS009X']", text: /IGSN: IEGRS009X/
    assert_select "a[data-atlas-doi][href='https://doi.org/10.1093/petrology/egab042']", text: /DOI: 10.1093\/petrology\/egab042/
    assert_select "[data-atlas-method]", text: "WD-XRF"
    assert_includes response.body, "Fe₂O₃(T)"

    post fork_atlas_assay_path(georoc_assay)
    forked = UserSample.order(:id).last
    assert_includes forked.notes, "IGSN: IEGRS009X"
    assert_includes forked.notes, "DOI: 10.1093/petrology/egab042"
  end

  test "SampleEstimatorService persists spatial_provenance with Kish n_eff and renders Contributing Reference Assays drawer and Calibration Index" do
    6.times do |i|
      ReferenceAssay.create!(
        source: i.zero? ? "usgs_ds801" : "usgs_ngdb",
        external_id: "PROV-REF-#{i}",
        rock_type: "glacial_clay",
        latitude: 47.61 + (i * 0.008),
        longitude: -122.33 - (i * 0.008),
        oxides: {
          "SiO2" => 59.0 + i * 0.5, "Al2O3" => 17.5 - i * 0.2, "Fe2O3" => 6.2,
          "CaO" => 2.8, "MgO" => 2.2, "Na2O" => 2.1, "K2O" => 2.4,
          "TiO2" => 0.85, "P2O5" => 0.15, "MnO" => 0.10, "LOI" => 6.7 - i * 0.3
        },
        raw_metadata: { "locality" => "Puget Till Outcrop #{i}" }
      )
    end

    sample = UserSample.create!(
      title: "Capitol Hill Glacial Clay",
      material_category: :wild_clay,
      latitude: 47.615,
      longitude: -122.335
    )

    soil = SoilProfile.create!(
      source: "usda_ssurgo",
      mukey: "991234",
      map_unit_name: "Kitsap silt loam",
      component_name: "Kitsap",
      component_percent: 80,
      horizons: [
        { "hzname" => "Ap", "top_cm" => 0, "bottom_cm" => 18, "clay_pct" => 16.0, "silt_pct" => 62.0, "sand_pct" => 22.0 },
        { "hzname" => "2Btg", "top_cm" => 18, "bottom_cm" => 75, "clay_pct" => 41.0, "silt_pct" => 47.0, "sand_pct" => 12.0, "plasticity_index" => 21.0, "caco3_pct" => 0.0 }
      ]
    )
    sample.update!(soil_profile: soil)

    assay = Inference::SampleEstimatorService.call(sample)
    assert_equal 6, assay.spatial_provenance["sample_count"]
    assert_operator assay.spatial_provenance["kish_n_eff"].to_f, :>, 1.0
    assert_equal 6, assay.matched_assay_ids.size
    assert_equal 6, assay.matched_reference_assays.size

    get sample_path(sample)
    assert_response :success
    assert_includes response.body, "Calibration Index"
    assert_includes response.body, "RO₂ + R₂O₅ Formers"
    assert_includes response.body, "Fe₂O₃(T)"
    assert_includes response.body, "After Stull (1912"
    assert_select "details[data-contributing-assays-drawer]" do
      assert_select "tr[data-contributing-assay-id]", count: 6
    end
    assert_select "[data-pedogenic-horizon-decoded]", text: /argillic illuvial silicate clay accumulation/
    assert_select "[data-pedogenic-horizon-decoded]", text: /strong gleying/
  end

  test "Stoichiometric R2O5 pentoxides, Stull high-alumina clay unification, and USDA pedogenic horizon decoder behave accurately" do
    assert_equal "R2O5", CeramicOxides::ALL_OXIDE_GROUPS["P2O5"]
    assert_equal "R2O5", CeramicOxides::ALL_OXIDE_GROUPS["V2O5"]

    umf = Chemistry::UmfCalculator.call(
      { "SiO2" => 60.0, "Al2O3" => 18.0, "CaO" => 8.0, "K2O" => 4.0, "P2O5" => 1.5, "LOI" => 8.5 },
      minor_oxides: { "V2O5" => 0.4 }
    )
    assert_includes umf["glass_formers"].keys, "P2O5"
    assert_includes umf["glass_formers"].keys, "V2O5"

    # Raw unfluxed clay with Al2O3 > 1.05 UMF moles must be Unfused / Refractory on Stull chart (matching BlendRecipeBuilder)
    raw_clay_zone = stull_zone_for(al2o3: 2.15, sio2: 16.40)
    assert_equal :unfused_refractory, raw_clay_zone[:zone]

    assert_includes decode_pedogenic_horizon("Bt2"), "argillic illuvial silicate clay accumulation"
    assert_includes decode_pedogenic_horizon("Bk"), "calcic pedogenic CaCO₃ accumulation"
    assert_includes decode_pedogenic_horizon("2Cr"), "2nd parent material"
    assert_includes decode_pedogenic_horizon("2Cr"), "weathered/soft saprolitic bedrock"
    assert_includes decode_pedogenic_horizon("Bss"), "vertic slickensides"
    assert_nil decode_pedogenic_horizon("0–5 cm")
  end
end
