# frozen_string_literal: true

require "test_helper"
require "csv"
require "rexml/document"

class GeologyReviewP7Track10Test < ActionDispatch::IntegrationTest
  include EducationalLinksHelper

  setup do
    WebMock.reset!
    Rails.cache.clear
  end

  test "Track 10A-1: OGC WMS omits synthetic squares, disjoint WFS polygons keep distinct IDs, projected meters are rejected, and US/CA/EU borders route cleanly" do
    stub_request(:get, %r{macrostrat\.org/api/v2/geologic_units/map})
      .to_return(status: 200, body: { type: "FeatureCollection", features: [] }.to_json, headers: { "Content-Type" => "application/json" })

    # 1. Attribute-only WMS GetFeatureInfo fallback (GSJ Japan) sends STYLES='' and stores boundary: nil (never a synthetic 0.01 deg box)
    stub_request(:get, %r{gbank\.gsj\.jp/seamless/v2/api/1\.3\.1/legend\.json})
      .to_return(status: 503, body: "")
    gsj_stub = stub_request(:get, %r{ows\.gsj\.jp/ows/seamlessgeology200k_d_en})
      .with(query: hash_including("STYLES" => ""))
      .to_return(
        status: 200,
        headers: { "Content-Type" => "application/json" },
        body: {
          type: "FeatureCollection",
          features: [
            {
              type: "Feature",
              properties: {
                symbol: "N3_sn",
                group_en: "Seto Group",
                lithology_en: "Kaolinitic clay and mudstone",
                formationAge_en: "Pliocene"
              }
            }
          ]
        }.to_json
      )

    jp_unit = SamplesController.lookup_geologic_unit(lat: 35.2450, lng: 137.1050, material_category: "wild_clay")
    assert_requested gsj_stub, times: 1
    assert_not_nil jp_unit
    assert_nil jp_unit.boundary, "WMS GetFeatureInfo without polygon geometry must never fabricate a synthetic square boundary"

    # 2. Disjoint BGS WFS/OGC polygons with identical formation code ('STAUST') receive distinct macrostrat_ids
    stub_request(:get, %r{ogcapi\.bgs\.ac\.uk/collections/bgsgeology625kbedrock/items})
      .to_return(
        {
          status: 200,
          headers: { "Content-Type" => "application/geo+json" },
          body: {
            type: "FeatureCollection",
            features: [
              {
                type: "Feature",
                id: "BGS.POLY.WEST",
                properties: { lex: "STAUST", lex_d: "St Austell Granite", rcs_d: "Granite" },
                geometry: {
                  type: "Polygon",
                  coordinates: [ [ [ -4.90, 50.33 ], [ -4.87, 50.33 ], [ -4.87, 50.36 ], [ -4.90, 50.36 ], [ -4.90, 50.33 ] ] ]
                }
              }
            ]
          }.to_json
        },
        {
          status: 200,
          headers: { "Content-Type" => "application/geo+json" },
          body: {
            type: "FeatureCollection",
            features: [
              {
                type: "Feature",
                id: "BGS.POLY.EAST",
                properties: { lex: "STAUST", lex_d: "St Austell Granite", rcs_d: "Granite" },
                geometry: {
                  type: "Polygon",
                  coordinates: [ [ [ -4.80, 50.37 ], [ -4.76, 50.37 ], [ -4.76, 50.40 ], [ -4.80, 50.40 ], [ -4.80, 50.37 ] ] ]
                }
              }
            ]
          }.to_json
        }
      )

    west_unit = SamplesController.lookup_geologic_unit(lat: 50.3440, lng: -4.8850, material_category: "crushed_rock")
    east_unit = SamplesController.lookup_geologic_unit(lat: 50.3850, lng: -4.7800, material_category: "crushed_rock")
    assert_not_equal west_unit.macrostrat_id, east_unit.macrostrat_id
    assert west_unit.reload.boundary.contains?(Geolocatable.factory.point(-4.8850, 50.3440))

    # 3. Projected NZTM meters (>180 deg) in WFS are rejected cleanly & srsName=EPSG:4326 is passed
    gns_stub = stub_request(:get, %r{maps\.gns\.cri\.nz/geology/wfs})
      .with(query: hash_including("srsName" => "EPSG:4326"))
      .to_return(
        status: 200,
        headers: { "Content-Type" => "application/json" },
        body: {
          type: "FeatureCollection",
          features: [
            {
              type: "Feature",
              properties: { stratigraphic_unit_name: "Projected Unit", main_rock: "Rhyolite" },
              geometry: {
                type: "Polygon",
                coordinates: [ [ [ 1_680_000.0, 6_120_000.0 ], [ 1_685_000.0, 6_120_000.0 ], [ 1_685_000.0, 6_125_000.0 ], [ 1_680_000.0, 6_120_000.0 ] ] ]
              }
            }
          ]
        }.to_json
      )

    nz_bad = SamplesController.lookup_geologic_unit(lat: -35.0390, lng: 173.9020, material_category: "wild_clay")
    assert_requested gns_stub, times: 1
    assert_nil nz_bad

    # 4. US vs Canada / Mexico / USVI / Westerwald DE coordinate routing & Tier 0b mesoscale trunk guard
    assert Clients::UsgsNldiClient.us_coordinates?(47.2529, -122.4443), "Tacoma WA is US"
    assert Clients::UsgsNldiClient.us_coordinates?(55.3422, -131.6461), "Ketchikan AK is US"
    assert Clients::UsgsNldiClient.us_coordinates?(18.3358, -64.8963), "St Thomas USVI is US"
    assert_not Clients::UsgsNldiClient.us_coordinates?(44.6775, -77.9492), "Blue Mountain ON Canada is NOT US"
    assert_not Clients::UsgsNldiClient.us_coordinates?(45.5017, -73.5673), "Montreal QC Canada is NOT US"
    assert_not Clients::UsgsNldiClient.us_coordinates?(48.4284, -123.3656), "Victoria Vancouver Island BC is NOT US"
    assert_not Clients::UsgsNldiClient.us_coordinates?(60.7212, -135.0568), "Whitehorse Yukon Canada is NOT US"
    assert_not Clients::UsgsNldiClient.us_coordinates?(25.6866, -100.3161), "Monterrey Mexico is NOT US"

    assert_equal :europe_egdi, Clients::InternationalGeologyClient.region_for(50.4530, 7.6740), "Westerwald DE must route to :europe_egdi"

    # Continental trunk watershed (> 25,000 km2) is skipped by Tier 0b so distant headwaters don't override delta clays
    big_poly = RGeo::GeoJSON.decode(
      {
        "type" => "Polygon",
        "coordinates" => [ [ [ 4.0, 46.0 ], [ 10.0, 46.0 ], [ 10.0, 52.5 ], [ 4.0, 52.5 ], [ 4.0, 46.0 ] ] ]
      },
      geo_factory: RGeo::Cartesian.preferred_factory(srid: 4326)
    )
    3.times do |i|
      ReferenceAssay.create!(
        source: "foregs_gemas",
        external_id: "ALPINE-HEAD-#{i}",
        rock_type: "alluvial_clay",
        latitude: 47.0 + (i * 0.01),
        longitude: 8.0,
        oxides: { "SiO2" => 52.0, "Al2O3" => 29.0, "Fe2O3" => 4.0, "CaO" => 1.0, "MgO" => 1.0, "Na2O" => 1.0, "K2O" => 3.0, "TiO2" => 1.0, "LOI" => 8.0 }
      )
    end
    delta_sample = UserSample.create!(
      title: "Rhine Delta Clay",
      material_category: :wild_clay,
      latitude: 52.0115,
      longitude: 4.7105,
      upstream_catchment: big_poly,
      catchment_metadata: { "source" => "merit_hydro", "comid" => "MERIT-RHINE", "area_sq_km" => 165_000.0 }
    )
    res = Inference::BaselineEstimatorService.call(delta_sample)
    assert_not_equal :upstream_catchment, res.strategy
    assert res.reasoning_log.any? { |l| l.include?("Tier 0b skipped") && l.include?("exceeds 25000 km²") }
  end

  test "Track 10A-2: EarthChem QA/FeO hierarchy, bulk multi-source mixed-XRD upsert_all, Tellus partial-leach rejection, and Li2O/halloysite seeds" do
    # 1. EarthchemRestClient: fe2o3=0.0 never masks feot=8.5, and unclosed partial digests (sum=62%) + Null Island are skipped
    stub_request(:get, %r{api\.earthchem\.org/v4/specimens})
      .to_return(
        status: 200,
        headers: { "Content-Type" => "application/json" },
        body: {
          features: [
            {
              type: "Feature",
              geometry: { type: "Point", coordinates: [ -6.215, 55.072 ] },
              properties: {
                igsn: "IECBAS001",
                rock_name: "basalt",
                sio2: 49.2, al2o3: 14.8, fe2o3: 0.0, feot: 10.0, cao: 10.5, mgo: 7.4,
                na2o: 2.5, k2o: 0.5, tio2: 1.8, p2o5: 0.2, mno: 0.18, h2o_plus: 1.2
              }
            },
            {
              type: "Feature",
              geometry: { type: "Point", coordinates: [ -6.220, 55.080 ] },
              properties: { igsn: "IECBAD002", sio2: 48.0, al2o3: 14.0 }
            },
            {
              type: "Feature",
              geometry: { type: "Point", coordinates: [ 0.0, 0.0 ] },
              properties: {
                igsn: "IECNULL03",
                sio2: 60.0, al2o3: 18.0, feot: 5.0, cao: 5.0, mgo: 3.0, na2o: 3.0, k2o: 3.0, loi: 2.0
              }
            }
          ]
        }.to_json
      )

    imported = Clients::EarthchemRestClient.sync_bbox(bbox: { min_lat: 54.5, max_lat: 55.5, min_lng: -6.8, max_lng: -5.8 })
    assert_equal 1, imported
    bas = ReferenceAssay.find_by!(source: "earthchem", external_id: "IECBAS001")
    assert_operator bas.oxides["Fe2O3"], :>, 10.8, "fe2o3=0.0 must not shadow feot=10.0"
    assert_in_delta 100.0, bas.oxides.values.sum, 0.02
    assert_nil ReferenceAssay.find_by(external_id: "IECBAD002")
    assert_nil ReferenceAssay.find_by(external_id: "IECNULL03")

    # 2. InternationalCsvImporter bulk: true handles multi-source rows mixing XRD and non-XRD without upsert_all key mismatch
    mixed_csv = <<~CSV
      source,external_id,rock_type,latitude,longitude,SiO2,Al2O3,Fe2O3,CaO,MgO,Na2O,K2O,TiO2,LOI,quartz,kaolinite,halloysite
      sgu_sweden,BULK-SE-1,fire_clay,56.20,12.56,58.0,27.5,1.8,0.3,0.6,0.2,1.6,1.2,8.8,28,54,0
      ngu_norway,BULK-NO-1,pegmatite,58.54,7.81,65.3,18.8,0.1,0.3,0.1,2.7,12.4,0.02,0.28,,,
    CSV
    bulk_res = Ingestion::InternationalCsvImporter.new(StringIO.new(mixed_csv), bulk: true).call
    assert_equal 2, bulk_res.created
    assert_equal 54.0, ReferenceAssay.find_by!(source: "sgu_sweden", external_id: "BULK-SE-1").xrd_mineralogy["kaolinite"]
    assert_equal({}, ReferenceAssay.find_by!(source: "ngu_norway", external_id: "BULK-NO-1").xrd_mineralogy)

    # 3. Tellus partial aqua-regia ICP columns are ignored & LOI_1000_pct takes priority over LOI_450_pct
    tellus_both_csv = <<~CSV
      SITE_ID,LAT_WGS84,LONG_WGS84,ROCK_TYPE,XRFS_SiO2_pct,XRFS_Al2O3_pct,XRFS_Fe2O3_pct,XRFS_CaO_pct,XRFS_MgO_pct,XRFS_Na2O_pct,XRFS_K2O_pct,XRFS_TiO2_pct,LOI_450_pct,LOI_1000_pct,ICP_Al_pct
      TELLUS-DUAL-1,53.35,-6.26,marl,48.0,13.0,4.5,11.0,2.0,0.8,2.3,0.7,3.2,17.7,1.1
    CSV
    Ingestion::InternationalCsvImporter.new(StringIO.new(tellus_both_csv), source: "gsi_tellus").call
    dual = ReferenceAssay.find_by!(source: "gsi_tellus", external_id: "TELLUS-DUAL-1")
    assert_in_delta 17.7, dual.oxides["LOI"], 0.2
    assert_equal 3.2, dual.raw_metadata["loi_450_organic_pct"]

    aqua_only_csv = <<~CSV
      SITE_ID,LAT_WGS84,LONG_WGS84,ROCK_TYPE,XRFS_SiO2_pct,ICP_Al_pct
      TELLUS-AQUA-ONLY,53.35,-6.26,clay,60.0,1.2
    CSV
    aqua_res = Ingestion::InternationalCsvImporter.new(StringIO.new(aqua_only_csv), source: "gsi_tellus").call
    assert_equal 0, aqua_res.imported

    # 4. Seeded Greenbushes Li2O closes to 100.0%, Matauri Bay & Hadong carry distinct halloysite XRD, and Boom/Somero carry smectite/chlorite
    Ingestion::InternationalAtlasSeeder.call
    gb = ReferenceAssay.find_by!(external_id: "GA-AU-GREENBUSHES-01")
    assert_in_delta 100.0, gb.oxides.values.sum + gb.minor_oxides["Li2O"].to_f, 0.02

    matauri = ReferenceAssay.find_by!(external_id: "GNS-NZ-MATAURI-HALLOY")
    assert_equal 89.0, matauri.xrd_mineralogy["halloysite"]
    assert_nil matauri.xrd_mineralogy["kaolinite"]

    boom = ReferenceAssay.find_by!(external_id: "DOV-BE-BOOM-CLAY")
    assert_equal 20.0, boom.xrd_mineralogy["smectite"]

    somero = ReferenceAssay.find_by!(external_id: "GTK-FI-SOMERO-CLAY")
    assert_equal 11.0, somero.xrd_mineralogy["chlorite"]

    bailey = MineralOccurrence.find_by!(external_id: "INTL-CA-07")
    assert_equal "intl_curated_atlas", bailey.source
    assert_includes bailey.name, "082ESE037"
  end

  test "Track 10B: CIPW ASI phase boundary, Cornwall Stone hydrothermal norm, stoichiometric carbonate cap, unified TAS, Nepheline Syenite eutectic, and GlobalClayMineralogyService" do
    # 1. Egersund Anorthosite: zero Corundum + Diopside coexistence and zero trace-LOI Calcite
    egersund_norm = Chemistry::NormativeMineralogyService.call(
      {
        "SiO2" => 53.40, "Al2O3" => 27.80, "Fe2O3" => 1.35, "CaO" => 11.20, "MgO" => 0.85,
        "Na2O" => 4.15, "K2O" => 0.55, "TiO2" => 0.22, "P2O5" => 0.05, "MnO" => 0.02, "LOI" => 0.40
      },
      material_category: "crushed_rock"
    )
    assert_equal :cipw_igneous, egersund_norm.mode
    eg_keys = egersund_norm.minerals.map { |m| m[:key] }
    assert_not(eg_keys.include?("corundum") && eg_keys.include?("diopside"), "Corundum and Diopside must never coexist in CIPW norm")
    assert_not_includes eg_keys, "calcite"
    assert_operator egersund_norm.total_feldspars_pct, :>, 85.0

    # 2. St Austell Cornwall Stone (LOI 1.72%, ASI ~1.15): Hydrothermal China Stone rational norm (Kaolinite + Illite, zero Corundum/Calcite)
    cornwall_bm = Chemistry::WorldCeramicBenchmarks.find("cornwall_stone_uk")
    cornwall_norm = Chemistry::NormativeMineralogyService.call(
      cornwall_bm.oxides,
      material_category: "crushed_rock",
      minor_oxides: cornwall_bm.minor_oxides
    )
    assert_equal :rational_clay, cornwall_norm.mode
    assert_includes cornwall_norm.mode_label, "China Stone"
    cw_keys = cornwall_norm.minerals.map { |m| m[:key] }
    assert_not_includes cw_keys, "corundum"
    assert_not_includes cw_keys, "calcite"
    assert_operator cornwall_norm.total_phyllosilicates_pct, :>, 10.0

    # 3. Matauri Bay Halloysite (0.05% CaO, 13.95% LOI): stoichiometric carbonate cap prevents fake Dolomite/Calcite
    matauri_bm = Chemistry::WorldCeramicBenchmarks.find("matauri_bay_halloysite_nz")
    matauri_norm = Chemistry::NormativeMineralogyService.call(matauri_bm.oxides, material_category: "wild_clay")
    assert_equal 0.0, matauri_norm.total_carbonates_pct

    # 4. Greenbushes Spodumene Pegmatite (Li2O = 2.85%): solves normative Spodumene
    gb_norm = Chemistry::NormativeMineralogyService.call(
      { "SiO2" => 68.20, "Al2O3" => 19.80, "Fe2O3" => 0.35, "CaO" => 0.28, "MgO" => 0.08, "Na2O" => 4.15, "K2O" => 2.75, "LOI" => 0.92 },
      material_category: "crushed_rock",
      minor_oxides: { "Li2O" => 2.85 }
    )
    spd = gb_norm.minerals.find { |m| m[:key] == "spodumene" }
    assert_not_nil spd
    assert_operator spd[:percent], :>, 25.0

    # 5. Unified TAS applicability suppresses mineral separates, hydrothermally altered Toseki, and cumulate anorthosites
    post import_learn_benchmark_path("evje_glamsland_feldspar_no")
    evje_sample = UserSample.order(:id).last
    assert_not Chemistry::WeatheringIndicesService.tas_applicable?(sample: evje_sample, assay_result: evje_sample.latest_assay_result)

    post import_learn_benchmark_path("arita_izumiyama_jp")
    arita_sample = UserSample.order(:id).last
    assert_not Chemistry::WeatheringIndicesService.tas_applicable?(sample: arita_sample, assay_result: arita_sample.latest_assay_result)
    arita_w = Chemistry::WeatheringIndicesService.call(arita_sample.latest_assay_result.oxides, material_category: "crushed_rock")
    assert_includes arita_w.weathering_regime, "Hydrothermally Altered Rock"

    # 6. Blue Mountain Nepheline Syenite (~60.7% SiO2, ~14.6% R2O) hits :kas_viscosity_paradox in EutecticGuideService
    neph_guide = Chemistry::EutecticGuideService.call(
      { "SiO2" => 60.40, "Al2O3" => 23.60, "Fe2O3" => 0.12, "CaO" => 0.68, "MgO" => 0.10, "Na2O" => 9.85, "K2O" => 4.65, "LOI" => 0.48 },
      material_category: "crushed_rock"
    )
    assert_equal :kas_viscosity_paradox, neph_guide.regime_key

    # 7. GlobalClayMineralogyService: \w* regexes match, 8 fractions close to 100.0%, and Andisol warns of extreme shrinkage
    andisol_profile = SoilProfile.new(
      source: "isric_soilgrids",
      mukey: "soilgrids:36.46:140.09",
      component_name: "Allophanic Volcanic Tephra Soil",
      max_clay_pct: 40.0,
      soil_ph: 5.7,
      cec: 28.0,
      latitude: 36.465,
      longitude: 140.096,
      horizons: [ { "hzname" => "Bw", "top_cm" => 20, "bottom_cm" => 60, "clay_pct" => 40.0, "ph" => 5.7, "cec_cmol_kg" => 28.0 } ]
    )
    andisol_prior = Chemistry::GlobalClayMineralogyService.call(soil_profile: andisol_profile)
    assert_equal "Allophanic / Halloysitic Volcanic Soil", andisol_prior.dominant_clay_family
    assert_includes andisol_prior.studio_note, "extreme irreversible drying shrinkage"
    assert_in_delta 100.0, andisol_prior.fractions.values.sum, 0.15
    assert_operator andisol_prior.fractions["fe_al_oxides"], :>, 5.0
  end

  test "Track 10C: Selectable Glazy vs Desktop Insight XML (preserving F & duplicate sample names), /learn script CSV compatibility, proportional Glazy UMF URL, and BibTeX provenance" do
    Ingestion::InternationalAtlasSeeder.call

    # 1. Import Cornwall Stone benchmark -> copies Rb trace (480 ppm), preserves F (0.85%) in both XML targets, and cites BGS in BibTeX
    post import_learn_benchmark_path("cornwall_stone_uk")
    cw_sample = UserSample.order(:id).last
    cw_assay = cw_sample.latest_assay_result
    assert_equal "xrf", cw_assay.analysis_method
    assert_in_delta 480.0, cw_assay.trace_elements_ppm["Rb"].to_f, 1.0

    # Target A: Desktop Insight Material XML (<materials version="1.0">)
    get sample_insight_xml_export_path(cw_sample, target: "insight_materials", download: 1)
    assert_response :success
    assert_includes response.headers["Content-Disposition"], "insight-materials.xml"
    mat_doc = REXML::Document.new(response.body)
    f_el = mat_doc.elements["/materials/material/oxides/oxide[@sym='F']"]
    assert_not_nil f_el, "Fluorine (0.85 wt%) must be preserved in Insight XML material oxides"
    assert_equal "0.85", f_el.attributes["amt"]

    # Target B: Glazy / Insight-Live Recipe XML (<recipes version="1.0">)
    get sample_insight_xml_export_path(cw_sample, target: "glazy_recipe", download: 1)
    assert_response :success
    assert_includes response.headers["Content-Disposition"], "glazy-recipe.xml"
    rec_doc = REXML::Document.new(response.body)
    solo_line = rec_doc.elements["/recipes/recipe/recipelines/recipeline"]
    assert_not_nil solo_line
    assert_equal "100.000", solo_line.attributes["amount"]
    assert_nil solo_line.attributes["added"]
    assert_not_nil rec_doc.elements["/recipes/materials/material/oxides/oxide[@sym='F']"]

    # Blend XML with two identically titled samples + Desktop Insight Materials target
    twin_a = UserSample.create!(title: "Creek Clay", material_category: :wild_clay, latitude: 47.25, longitude: -122.44)
    twin_a.assay_results.create!(source_type: :verified_lab_xrf, oxides: { "SiO2" => 62.0, "Al2O3" => 18.0, "Fe2O3" => 6.0, "CaO" => 2.0, "MgO" => 2.0, "Na2O" => 1.5, "K2O" => 2.5, "LOI" => 6.0 })
    twin_b = UserSample.create!(title: "Creek Clay", material_category: :crushed_rock, latitude: 47.26, longitude: -122.45)
    twin_b.assay_results.create!(source_type: :verified_lab_xrf, oxides: { "SiO2" => 66.0, "Al2O3" => 19.0, "Fe2O3" => 0.5, "CaO" => 1.0, "MgO" => 0.2, "Na2O" => 3.0, "K2O" => 10.0, "LOI" => 0.3 })

    get export_insight_xml_blends_path(
      sample_ids: [ twin_a.id, twin_b.id ],
      stock_keys: [ "whiting" ],
      target_cone: "10",
      surface: "gloss",
      target: "insight_materials"
    )
    assert_response :success
    assert_includes response.headers["Content-Disposition"], "insight-materials.xml"
    blend_mats_doc = REXML::Document.new(response.body)
    assert_nil blend_mats_doc.elements["/recipes"]
    mat_names = blend_mats_doc.get_elements("/materials/material").map { |el| el.attributes["name"] }
    assert_equal mat_names.uniq.size, mat_names.size, "Duplicate sample titles must be disambiguated in XML export"

    # 2. Verify /learn Python & R starter scripts reference 100% real ScientificCsvSerializer columns & match CIA
    csv_str = Exporters::ScientificCsvSerializer.call(cw_sample)
    parsed_csv = CSV.parse(csv_str, headers: true)
    csv_headers = parsed_csv.headers

    py_code = learn_python_snippet
    r_code = learn_r_snippet
    %w[
      title SiO2_wt_pct Al2O3_wt_pct Fe2O3_wt_pct CaO_wt_pct MgO_wt_pct
      Na2O_wt_pct K2O_wt_pct TiO2_wt_pct P2O5_wt_pct MnO_wt_pct LOI_wt_pct cia umf_si_al_molar
    ].each do |col|
      assert_includes csv_headers, col
      assert_includes py_code, col
    end
    %w[SiO2_wt_pct Al2O3_wt_pct CaO_wt_pct P2O5_wt_pct MnO_wt_pct].each do |col|
      assert_includes r_code, col
    end

    row = parsed_csv.first
    m_al = row["Al2O3_wt_pct"].to_f / 101.96
    m_ca_ap = [ (row["CaO_wt_pct"].to_f / 56.08) - ((10.0 / 3.0) * (row["P2O5_wt_pct"].to_f / 141.94)), 0.0 ].max
    m_na = row["Na2O_wt_pct"].to_f / 61.98
    m_k  = row["K2O_wt_pct"].to_f / 94.20
    m_ca_star = row["LOI_wt_pct"].to_f >= 2.5 ? [ m_ca_ap, m_na ].min : m_ca_ap
    py_cia = (100.0 * m_al / (m_al + m_ca_star + m_na + m_k)).round(1)
    assert_in_delta row["cia"].to_f, py_cia, 0.15

    # 3. glazy_similar_umf_url preserves Si:Al ratio on high-Al2O3 halloysite (~2.38 : 1, not 6.0 : 1)
    matauri_umf = Chemistry::UmfCalculator.call(Chemistry::WorldCeramicBenchmarks.find("matauri_bay_halloysite_nz").oxides)
    glazy_url = glazy_similar_umf_url(matauri_umf)
    params = Rack::Utils.parse_query(URI.parse(glazy_url).query)
    assert_equal "umfAnalysis", params["analysisName"]
    assert_equal "true", params["photo"]
    si_mid = (params["sio2_min"].to_f + params["sio2_max"].to_f) / 2.0
    al_mid = (params["al2o3_min"].to_f + params["al2o3_max"].to_f) / 2.0
    assert_in_delta 2.38, si_mid / al_mid, 0.25

    # 4. BibTeX cites both WorldCeramicBenchmarks & BGS 625k (not 'Macrostrat #17...')
    bgs_unit = GeologicUnit.create!(
      macrostrat_id: 1_700_123_456,
      name: "St Austell Granite Intrusion",
      age: "Permian",
      map_scale: "small",
      lithology: {
        "raw" => "granite, kaolinised leucogranite",
        "provider_code" => "bgs_uk",
        "provider_label" => "BGS 625k",
        "ref_source" => "British Geological Survey 1:625k Bedrock (OGL v3.0)",
        "url" => "https://www.bgs.ac.uk/mineralsuk/"
      }
    )
    cw_sample.update!(geologic_unit: bgs_unit)
    bib = Exporters::BibtexCitationSerializer.call(cw_sample.reload)
    assert_includes bib, "world_benchmark_cornwall_stone_uk"
    assert_includes bib, "British Geological Survey"
    assert_not_includes bib, "Macrostrat Geologic Map Unit"
  end
end
