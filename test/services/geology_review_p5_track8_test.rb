# frozen_string_literal: true

require "test_helper"
require "rexml/document"

class GeologyReviewP5Track8Test < ActionDispatch::IntegrationTest
  setup do
    WebMock.reset!
  end

  test "Track 8A: MeritWatershedClient delineates upstream catchment for non-US alluvial clay and unlocks Tier 0b baseline" do
    # Seed upstream kaolin assays inside the Westerwald / Rhine tributary polygon (Germany)
    3.times do |idx|
      ReferenceAssay.create!(
        source: "foregs_gemas",
        external_id: "WW-BASIN-#{idx}",
        rock_type: "stoneware_clay",
        latitude: 50.460 + (idx * 0.005),
        longitude: 7.680,
        oxides: {
          "SiO2" => 61.5, "Al2O3" => 25.8, "Fe2O3" => 1.2, "CaO" => 0.3, "MgO" => 0.5,
          "Na2O" => 0.2, "K2O" => 2.3, "TiO2" => 1.3, "P2O5" => 0.05, "MnO" => 0.01, "LOI" => 6.84
        }
      )
    end

    merit_stub = stub_request(:get, %r{mghydro\.com/app/watershed_api})
      .to_return(
        status: 200,
        headers: { "Content-Type" => "application/geo+json" },
        body: {
          type: "FeatureCollection",
          features: [
            {
              type: "Feature",
              properties: { hybas_id: "20804412", river_name: "Brexbach (Westerwald)" },
              geometry: {
                type: "Polygon",
                coordinates: [ [
                  [ 7.64, 50.44 ],
                  [ 7.74, 50.44 ],
                  [ 7.74, 50.52 ],
                  [ 7.64, 50.52 ],
                  [ 7.64, 50.44 ]
                ] ]
              }
            }
          ]
        }.to_json
      )

    sample = UserSample.create!(
      title: "Brexbach River Floodplain Clay (Westerwald)",
      material_category: :wild_clay,
      latitude: 50.4530,
      longitude: 7.6740
    )

    basin = FluvialCatchmentLookupJob.perform_now(sample.id)
    assert_not_nil basin
    assert_requested merit_stub, times: 1

    sample.reload
    assert_not_nil sample.upstream_catchment
    assert_equal "merit_hydro", sample.catchment_metadata["source"]
    assert_equal "MERIT-20804412", sample.catchment_metadata["comid"]
    assert_equal "Brexbach (Westerwald)", sample.catchment_metadata["gnis_name"]
    assert_operator sample.catchment_metadata["area_sq_km"].to_f, :>, 10.0

    est = sample.latest_heuristic_assay_result
    assert_not_nil est
    assert est.reasoning_log.any? { |l| l.include?("Tier 0b hit") && l.include?("MERIT-20804412") }
    assert_operator est.oxides["Al2O3"], :>, 22.0
  end

  test "Track 8A: OverpassQuarryClient discovers multilingual OSM clay/kaolin quarries and skips coal pits" do
    overpass_stub = stub_request(:post, "https://overpass-api.de/api/interpreter")
      .to_return(
        status: 200,
        headers: { "Content-Type" => "application/json" },
        body: {
          elements: [
            {
              type: "way",
              id: 88112233,
              center: { lat: 50.4580, lon: 7.6810 },
              tags: {
                "landuse" => "quarry",
                "name" => "Tongrube Ransbach",
                "resource" => "clay",
                "operator" => "Sibelco Deutschland"
              }
            },
            {
              type: "node",
              id: 99223344,
              lat: 50.4610,
              lon: 7.6900,
              tags: {
                "landuse" => "quarry",
                "name" => "Alte Braunkohlegrube",
                "resource" => "lignite"
              }
            }
          ]
        }.to_json
      )

    stub_request(:get, %r{mrdata\.usgs\.gov/services/mrds})
      .to_return(status: 200, body: { type: "FeatureCollection", features: [] }.to_json, headers: { "Content-Type" => "application/json" })
    stub_request(:get, %r{data\.geus\.dk/egdi/wfs})
      .to_return(status: 200, body: { type: "FeatureCollection", features: [] }.to_json, headers: { "Content-Type" => "application/json" })

    results = MineralOccurrenceLookupJob.perform_now(50.4530, 7.6740, radius_km: 30)
    assert_requested overpass_stub, times: 1
    assert_equal 1, results.size

    occ = results.first
    assert_equal "osm_overpass", occ.source
    assert_equal "way/88112233", occ.external_id
    assert_equal "Tongrube Ransbach", occ.name
    assert_includes occ.commodities, "Clay"
    assert_equal "https://www.openstreetmap.org/way/88112233", occ.external_reference_url
    assert_equal "OpenStreetMap", occ.external_reference_label
  end

  test "Track 8A: InternationalGeologyClient enriches BGS UK, GSJ Japan, GA Australia, and GNS NZ units + EarthChem sync" do
    # 1. UK BGS OGC API fallback when Macrostrat returns empty
    stub_request(:get, %r{macrostrat\.org/api/v2/geologic_units/map})
      .to_return(status: 200, body: { type: "FeatureCollection", features: [] }.to_json, headers: { "Content-Type" => "application/json" })

    bgs_stub = stub_request(:get, %r{ogcapi\.bgs\.ac\.uk/collections/bgsgeology625kbedrock/items})
      .to_return(
        status: 200,
        headers: { "Content-Type" => "application/geo+json" },
        body: {
          type: "FeatureCollection",
          features: [
            {
              type: "Feature",
              id: "BGS.101",
              properties: {
                lex: "STAUST",
                lex_d: "St Austell Granite Intrusion",
                rcs_d: "Granite, kaolinised leucogranite",
                max_period: "Permian",
                min_period: "Carboniferous"
              },
              geometry: {
                type: "Polygon",
                coordinates: [ [ [ -4.90, 50.33 ], [ -4.86, 50.33 ], [ -4.86, 50.36 ], [ -4.90, 50.36 ], [ -4.90, 50.33 ] ] ]
              }
            }
          ]
        }.to_json
      )

    uk_unit = SamplesController.lookup_geologic_unit(lat: 50.3440, lng: -4.8850, material_category: "crushed_rock")
    assert_requested bgs_stub, times: 1
    assert_not_nil uk_unit
    assert_equal "St Austell Granite Intrusion", uk_unit.name
    assert_equal "BGS 625k", uk_unit.external_unit_badge_label
    assert_includes uk_unit.lithology_terms, "granite"

    # 2. Japan GSJ Seamless 200k English WMS GetFeatureInfo
    gsj_stub = stub_request(:get, %r{ows\.gsj\.jp/ows/seamlessgeology200k_d_en})
      .to_return(
        status: 200,
        headers: { "Content-Type" => "application/json" },
        body: {
          type: "FeatureCollection",
          features: [
            {
              type: "Feature",
              properties: {
                symbol: "N3_f",
                formationAge_en: "Pliocene",
                group_en: "Seto Group Non-marine Sediments",
                lithology_en: "Mudstone, kaolinitic clay and gravel"
              }
            }
          ]
        }.to_json
      )

    jp_unit = SamplesController.lookup_geologic_unit(lat: 35.2450, lng: 137.1050, material_category: "wild_clay")
    assert_requested gsj_stub, times: 1
    assert_not_nil jp_unit
    assert_equal "Seto Group Non-marine Sediments", jp_unit.name
    assert_equal "GSJ Seamless 200k", jp_unit.external_unit_badge_label
    assert_includes jp_unit.lithology_terms, "mudstone"

    # 3. Australia GA Surface Geology ArcGIS REST / WFS & New Zealand GNS QMAP WFS
    ga_stub = stub_request(:get, %r{services\.ga\.gov\.au/gis/services/GA_Surface_Geology/MapServer/0/query})
      .to_return(
        status: 200,
        headers: { "Content-Type" => "application/json" },
        body: {
          type: "FeatureCollection",
          features: [
            {
              type: "Feature",
              properties: {
                NAME: "Castlemaine Group",
                LITHOLOGY: "Slate, siltstone and sandstone",
                GEOLHIST: "Ordovician",
                STRATNO: "AU-VIC-441"
              }
            }
          ]
        }.to_json
      )

    au_unit = SamplesController.lookup_geologic_unit(lat: -36.7120, lng: 144.3150, material_category: "wild_clay")
    assert_requested ga_stub, times: 1
    assert_equal "Castlemaine Group", au_unit.name
    assert_equal "Geoscience Australia", au_unit.external_unit_badge_label

    gns_stub = stub_request(:get, %r{maps\.gns\.cri\.nz/gns/wfs})
      .to_return(
        status: 200,
        headers: { "Content-Type" => "application/json" },
        body: {
          type: "FeatureCollection",
          features: [
            {
              type: "Feature",
              properties: {
                stratigraphic_unit_name: "Kerikeri Volcanic Group Putahi Rhyolite",
                main_rock: "Rhyolite, hydrothermally altered halloysite clay",
                geological_age: "Pleistocene",
                identifier: "NZ-QMAP-12"
              }
            }
          ]
        }.to_json
      )

    nz_unit = SamplesController.lookup_geologic_unit(lat: -35.0390, lng: 173.9020, material_category: "wild_clay")
    assert_requested gns_stub, times: 1
    assert_equal "Kerikeri Volcanic Group Putahi Rhyolite", nz_unit.name
    assert_equal "GNS QMAP 250k", nz_unit.external_unit_badge_label

    # 4. EarthChem REST bbox sync
    ec_stub = stub_request(:get, %r{(?:api|portal)\.earthchem\.org/(?:petdb/v1|ecapi)/samples})
      .to_return(
        status: 200,
        headers: { "Content-Type" => "application/json" },
        body: {
          features: [
            {
              type: "Feature",
              geometry: { type: "Point", coordinates: [ 176.070, -38.685 ] },
              properties: {
                igsn: "IECNZ0001",
                sample_id: "TAUPO-RHY-1",
                rock_name: "rhyolite",
                locality: "Taupo Volcanic Zone",
                sio2: 73.2,
                al2o3: 13.5,
                feot: 2.1,
                cao: 1.6,
                mgo: 0.4,
                na2o: 4.3,
                k2o: 2.9,
                tio2: 0.25,
                loi: 1.5
              }
            }
          ]
        }.to_json
      )

    count = Clients::EarthchemRestClient.sync_bbox(
      bbox: { min_lat: -39.5, max_lat: -38.0, min_lng: 175.5, max_lng: 176.8 }
    )
    assert_requested ec_stub, times: 1
    assert_equal 1, count
    ec_assay = ReferenceAssay.find_by!(source: "earthchem", external_id: "IECNZ0001")
    assert_in_delta 73.2, ec_assay.oxides["SiO2"], 0.1
    assert_in_delta 2.33, ec_assay.oxides["Fe2O3"], 0.05
  end

  test "Track 8B: InternationalAtlasSeeder seeds all international target regions and semicolon FOREGS CSV imports cleanly" do
    seeded = Ingestion::InternationalAtlasSeeder.call
    assert_equal 56, seeded.assays.imported
    assert_equal 38, seeded.occurrences.imported

    # Idempotent re-run creates 0 duplicates
    reseeded = Ingestion::InternationalAtlasSeeder.call
    assert_equal 0, reseeded.assays.created
    assert_equal 0, reseeded.occurrences.created

    sources = ReferenceAssay.where(external_id: %w[
      NRCAN-SK-WHITEMUD-01 BGS-UK-CORNWALL-STONE BGR-DE-WESTERWALD-01
      GA-AU-BENDIGO-CLAY GNS-NZ-MATAURI-HALLOY CGS-ZA-NOORDHOEK-KAO GSJ-JP-ARITA-IZUMIYAMA
    ]).pluck(:source).uniq
    assert_equal 7, ReferenceAssay.where(external_id: %w[
      NRCAN-SK-WHITEMUD-01 BGS-UK-CORNWALL-STONE BGR-DE-WESTERWALD-01
      GA-AU-BENDIGO-CLAY GNS-NZ-MATAURI-HALLOY CGS-ZA-NOORDHOEK-KAO GSJ-JP-ARITA-IZUMIYAMA
    ]).count
    assert_includes sources, "nrcan_canada"
    assert_includes sources, "foregs_gemas"
    assert_includes sources, "ga_ozchem"
    assert_includes sources, "gns_petlab"
    assert_includes sources, "cgs_south_africa"
    assert_includes sources, "gsj_japan"

    westerwald = ReferenceAssay.find_by!(external_id: "BGR-DE-WESTERWALD-01")
    assert_equal 48.0, westerwald.xrd_mineralogy["kaolinite"]

    # Semicolon-delimited European FOREGS/GEMAS CSV import
    euro_csv = <<~CSV
      SAMPLE_ID;LATITUDE_WGS84;LONGITUDE_WGS84;ROCK_TYPE;SiO2_pct;Al2O3_pct;Fe2O3_pct;CaO_pct;MgO_pct;Na2O_pct;K2O_pct;TiO2_pct;LOI_pct
      GEMAS-AT-99;48.2082;16.3738;loess_clay;64.2;15.4;4.8;4.2;1.9;1.4;2.6;0.75;4.75
    CSV
    imp = Ingestion::InternationalCsvImporter.new(StringIO.new(euro_csv), source: "foregs_gemas").call
    assert_equal 1, imp.created
    at_row = ReferenceAssay.find_by!(source: "foregs_gemas", external_id: "GEMAS-AT-99")
    assert_in_delta 64.2, at_row.oxides["SiO2"], 0.2

    preset_keys = StudioSetting::REGION_PRESETS.map { |p| p[:key] }
    %w[canada europe_uk dach_europe australia new_zealand south_africa east_asia].each do |expected_key|
      assert_includes preset_keys, expected_key
    end
  end

  test "Track 8C & Insight XML: Digitalfire Insight XML exports single materials & full recipes, and /learn imports World Ceramic Benchmarks" do
    # 1. Dedicated /learn page renders World Ceramic Districts, OER, and Python/R snippets
    get learn_path
    assert_response :success
    assert_select "[data-world-ceramic-benchmarks] [data-benchmark-card]", 13
    assert_includes response.body, "St Austell Cornwall Stone"
    assert_includes response.body, "Westerwald Salt-Glaze Stoneware Clay"
    assert_includes response.body, "Arita Izumiyama Porcelain Stone"
    assert_includes response.body, "Matauri Bay Ultra-Pure Halloysite"
    assert_select "[data-python-lab-snippet]"
    assert_select "[data-r-lab-snippet]"

    # 2. 1-click import of Arita Izumiyama Porcelain Stone into Studio Workbench
    assert_difference -> { UserSample.count }, 1 do
      post import_learn_benchmark_path("arita_izumiyama_jp")
    end
    sample = UserSample.order(:id).last
    assert_redirected_to sample_path(sample)
    follow_redirect!
    assert_response :success
    assert_includes response.body, "Arita Izumiyama Porcelain Stone"
    assert_includes response.body, "Download Insight / Glazy XML"
    assert_select "a[data-glazy-umf-link]"
    assert_select "a[data-serc-cas-link]"

    # 3. Single-sample Digitalfire Desktop Insight Material XML export + Glazy Recipe XML target
    get sample_insight_xml_export_path(sample, download: 1, target: "insight_materials")
    assert_response :success
    assert_equal "application/xml", response.media_type
    assert_includes response.headers["Content-Disposition"], "attachment;"
    assert_includes response.headers["Content-Disposition"], "insight-materials.xml"

    doc = REXML::Document.new(response.body)
    mat_el = doc.elements["/materials/material"]
    assert_not_nil mat_el
    assert_includes mat_el.attributes["name"], "Arita Izumiyama Porcelain Stone"
    sio2_el = mat_el.elements["oxides/oxide[@sym='SiO2']"]
    assert_not_nil sio2_el
    assert_in_delta 78.4, sio2_el.attributes["amt"].to_f, 0.3

    # 4. Full Blend Recipe + Materials (+100% Bentonite addition) Glazy / Insight-Live Recipe XML export
    get export_insight_xml_blends_path(
      sample_ids: [ sample.id ],
      stock_keys: [ "whiting" ],
      target_cone: "10",
      surface: "gloss",
      atmosphere: "reduction",
      suspender_pct: "2.0",
      recipe_title: "Arita Izumiyama Celadon",
      target: "glazy_recipe"
    )
    assert_response :success
    assert_equal "application/xml", response.media_type
    assert_includes response.headers["Content-Disposition"], "glazy-recipe.xml"

    blend_doc = REXML::Document.new(response.body)
    rec_el = blend_doc.elements["/recipes/recipe"]
    assert_not_nil rec_el
    assert_equal "Arita Izumiyama Celadon", rec_el.attributes["name"]
    assert_equal "10", rec_el.attributes["cone"]
    assert_equal "Reduction", rec_el.attributes["atmosphere"]

    base_lines = rec_el.get_elements("recipelines/recipeline[not(@added)]")
    assert_equal 2, base_lines.size
    added_lines = rec_el.get_elements("recipelines/recipeline[@added='1']")
    assert_equal 1, added_lines.size
    assert_includes added_lines.first.attributes["material"], "Bentonite"
    assert_equal "2.000", added_lines.first.attributes["amount"]

    material_nodes = blend_doc.get_elements("/recipes/materials/material")
    assert_equal 3, material_nodes.size
  end
end
