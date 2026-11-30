# frozen_string_literal: true

require "test_helper"

class GeologyReviewP6Track9Test < ActionDispatch::IntegrationTest
  setup do
    WebMock.reset!
    Rails.cache.clear
  end

  test "Track 9A: InternationalGeologyClient resolves Sweden SGU, Finland GTK, Norway NGU, Dutch PDOK BRO, and South Korea KIGAM units" do
    stub_request(:get, %r{macrostrat\.org/api/v2/geologic_units/map})
      .to_return(status: 200, body: { type: "FeatureCollection", features: [] }.to_json, headers: { "Content-Type" => "application/json" })

    # Verify Korea vs Kyushu Japan boundary separation
    assert_equal :kigam_korea, Clients::InternationalGeologyClient.region_for(35.1950, 127.8420)
    assert_equal :gsj_japan, Clients::InternationalGeologyClient.region_for(33.1910, 129.9030)

    # 1. Sweden SGU OGC API - Features
    sgu_stub = stub_request(:get, %r{api\.sgu\.se/oppnadata/berggrund50k-250k/ogc/features/v1/collections/geologisk-enhet-yta/items})
      .to_return(
        status: 200,
        headers: { "Content-Type" => "application/geo+json" },
        body: {
          type: "FeatureCollection",
          features: [
            {
              type: "Feature",
              properties: {
                objektidentitet: "SGU-YTTERBY-1",
                bergart_tx: "Granitisk pegmatit",
                litologi: "Pegmatite, microcline and quartz",
                alder_tx: "Paleoproterozoic (1.8 Ga)"
              }
            }
          ]
        }.to_json
      )

    se_unit = SamplesController.lookup_geologic_unit(lat: 59.4265, lng: 18.3535, material_category: "crushed_rock")
    assert_requested sgu_stub, times: 1
    assert_equal "Granitisk pegmatit", se_unit.name
    assert_equal "SGU Sweden", se_unit.external_unit_badge_label
    assert_includes se_unit.lithology_terms, "pegmatite"

    # 2. Finland GTK ArcGIS REST / WFS
    gtk_stub = stub_request(:get, %r{gtkdata\.gtk\.fi/arcgis/rest/services/GTKTietotuotteet/SuomenKallioperakartta200k/MapServer/4/query})
      .to_return(
        status: 200,
        headers: { "Content-Type" => "application/json" },
        body: {
          type: "FeatureCollection",
          features: [
            {
              type: "Feature",
              properties: {
                OBJECTID: 4412,
                rock_name_en: "Rapakivi granite and pegmatite",
                age_en: "Mesoproterozoic"
              }
            }
          ]
        }.to_json
      )

    fi_unit = SamplesController.lookup_geologic_unit(lat: 60.6320, lng: 23.5180, material_category: "crushed_rock")
    assert_requested gtk_stub, times: 1
    assert_equal "Rapakivi granite and pegmatite", fi_unit.name
    assert_equal "GTK Finland 200k", fi_unit.external_unit_badge_label

    # 3. Norway NGU WFS
    ngu_stub = stub_request(:get, %r{geo\.ngu\.no/mapserver/BerggrunnWFS})
      .to_return(
        status: 200,
        headers: { "Content-Type" => "application/json" },
        body: {
          type: "FeatureCollection",
          features: [
            {
              type: "Feature",
              properties: {
                lokalid: "NGU-EGERSUND-9",
                hovedbergart_tekst: "Anorthosite",
                dannelsesalder_tekst: "Mesoproterozoic"
              }
            }
          ]
        }.to_json
      )

    no_unit = SamplesController.lookup_geologic_unit(lat: 58.4820, lng: 6.0240, material_category: "crushed_rock")
    assert_requested ngu_stub, times: 1
    assert_equal "Anorthosite", no_unit.name
    assert_equal "NGU Norway N250", no_unit.external_unit_badge_label

    # 4. Netherlands PDOK BRO WMS GetFeatureInfo
    pdok_stub = stub_request(:get, %r{service\.pdok\.nl/bzk/bro-bodemkaart/wms/v1_0})
      .to_return(
        status: 200,
        headers: { "Content-Type" => "application/json" },
        body: {
          type: "FeatureCollection",
          features: [
            {
              type: "Feature",
              properties: {
                maparea_id: "NL-BRO-TEGELEN",
                first_soilname: "Ooivaaggrond — zware zavel en klei (Rhine-Meuse)"
              }
            }
          ]
        }.to_json
      )

    nl_unit = SamplesController.lookup_geologic_unit(lat: 51.3410, lng: 6.1480, material_category: "wild_clay")
    assert_requested pdok_stub, times: 1
    assert_includes nl_unit.name, "Ooivaaggrond"
    assert_equal "PDOK BRO 50k", nl_unit.external_unit_badge_label

    # 5. South Korea KIGAM WMS GetFeatureInfo (gated on KIGAM_API_KEY)
    prev_kigam_key = ENV["KIGAM_API_KEY"]
    ENV["KIGAM_API_KEY"] = "test-kigam-key"
    begin
      kigam_stub = stub_request(:get, %r{data\.kigam\.re\.kr/openapi/wms})
        .to_return(
          status: 200,
          headers: { "Content-Type" => "application/json" },
          body: {
            type: "FeatureCollection",
            features: [
              {
                type: "Feature",
                properties: {
                  code: "KR-HADONG-AN",
                  unit_name_en: "Hadong-Sancheong Anorthosite Complex",
                  lithology_en: "Anorthosite and halloysite-kaolin saprolite",
                  age_en: "Paleoproterozoic"
                }
              }
            ]
          }.to_json
        )

      kr_unit = SamplesController.lookup_geologic_unit(lat: 35.1950, lng: 127.8420, material_category: "wild_clay")
      assert_requested kigam_stub, times: 1
      assert_equal "Hadong-Sancheong Anorthosite Complex", kr_unit.name
      assert_equal "KIGAM Korea 250k", kr_unit.external_unit_badge_label
    ensure
      ENV["KIGAM_API_KEY"] = prev_kigam_key
    end
  end

  test "Track 9A: RegionalMineralInventoryClient queries BC MINFILE & European EGDI WFS and Overpass parses Nordic/Dutch/Korean tags" do
    # 1. BC MINFILE WFS in British Columbia (filters out Cu-Au porphyry, keeps Kaolin)
    stub_request(:get, %r{mrdata\.usgs\.gov/services/mrds})
      .to_return(status: 200, body: { type: "FeatureCollection", features: [] }.to_json, headers: { "Content-Type" => "application/json" })
    stub_request(:post, "https://overpass-api.de/api/interpreter")
      .to_return(status: 200, body: { elements: [] }.to_json, headers: { "Content-Type" => "application/json" })

    bc_stub = stub_request(:get, %r{openmaps\.gov\.bc\.ca/geo/pub/wfs})
      .to_return(
        status: 200,
        headers: { "Content-Type" => "application/json" },
        body: {
          type: "FeatureCollection",
          features: [
            {
              type: "Feature",
              geometry: { type: "Point", coordinates: [ -124.3650, 49.7820 ] },
              properties: {
                MINFILE_NUMBER: "092F 137",
                NAME: "Lang Bay Kaolin",
                COMMODITY_NAMES: "Kaolin, Fireclay, Silica",
                SIGNIFICANT_MINERALS: "Kaolinite, Quartz",
                DEPOSIT_TYPE: "Residual Kaolin",
                STATUS_DESC: "Past Producer"
              }
            },
            {
              type: "Feature",
              geometry: { type: "Point", coordinates: [ -124.4000, 49.8000 ] },
              properties: {
                MINFILE_NUMBER: "092F 999",
                NAME: "Pure Gold Vein",
                COMMODITY_NAMES: "Gold, Silver",
                DEPOSIT_TYPE: "Epithermal Au"
              }
            }
          ]
        }.to_json
      )

    bc_results = MineralOccurrenceLookupJob.perform_now(49.7820, -124.3650, radius_km: 40)
    assert_requested bc_stub, times: 1
    assert_equal 1, bc_results.size
    assert_equal "bc_minfile", bc_results.first.source
    assert_equal "Lang Bay Kaolin", bc_results.first.name
    assert_equal "MINFILE #092F 137", bc_results.first.external_reference_label

    # 2. European EGDI WFS + Nordic/Dutch/Korean Overpass quarry tags
    egdi_stub = stub_request(:get, %r{data\.geus\.dk/egdi/wfs})
      .to_return(
        status: 200,
        headers: { "Content-Type" => "application/json" },
        body: {
          type: "FeatureCollection",
          features: [
            {
              type: "Feature",
              geometry: { type: "Point", coordinates: [ 7.8120, 58.5410 ] },
              properties: {
                identifier: "EGDI-NO-GLAMSLAND",
                name: "Glamsland Pegmatite Quarry",
                maincommodity: "Feldspar; Quartz",
                status: "Producer"
              }
            }
          ]
        }.to_json
      )

    stub_request(:post, "https://overpass-api.de/api/interpreter")
      .to_return(
        status: 200,
        headers: { "Content-Type" => "application/json" },
        body: {
          elements: [
            { type: "node", id: 7001, lat: 58.55, lon: 7.82, tags: { "landuse" => "quarry", "name" => "Evje Fältspatsbrott" } },
            { type: "node", id: 7002, lat: 58.56, lon: 7.83, tags: { "landuse" => "quarry", "name" => "Tegelen Kleigroeve" } },
            { type: "node", id: 7003, lat: 58.57, lon: 7.84, tags: { "historic" => "mine", "name" => "하동 고령토 광산" } }
          ]
        }.to_json
      )

    no_results = MineralOccurrenceLookupJob.perform_now(58.5410, 7.8120, radius_km: 35)
    assert_requested egdi_stub, times: 1
    assert_equal 4, no_results.size
    by_name = no_results.index_by(&:name)
    assert_equal "egdi_minerals4eu", by_name["Glamsland Pegmatite Quarry"].source
    assert_includes by_name["Evje Fältspatsbrott"].commodities, "Feldspar"
    assert_includes by_name["Tegelen Kleigroeve"].commodities, "Clay"
    assert_includes by_name["하동 고령토 광산"].commodities, "Kaolin"
  end

  test "Track 9B: CsiroSlgaClient & GlobalClayMineralogyService compute CSIRO and Ito-Wagai clay priors and render in _soil_profile_card" do
    original_cache = Rails.cache
    Rails.cache = ActiveSupport::Cache::MemoryStore.new

    slga_stub = stub_request(:get, %r{esoil\.io/TERNLandscapes/RasterProductsAPI/Drill})
      .with(query: hash_including("COGPath" => Clients::CsiroSlgaClient::ATTRIBUTES[:kaolinite]))
      .to_return(status: 200, body: { value: 68.4 }.to_json, headers: { "Content-Type" => "application/json" })
    stub_request(:get, %r{esoil\.io/TERNLandscapes/RasterProductsAPI/Drill})
      .with(query: hash_including("COGPath" => Clients::CsiroSlgaClient::ATTRIBUTES[:illite]))
      .to_return(status: 200, body: { value: 21.6 }.to_json, headers: { "Content-Type" => "application/json" })
    stub_request(:get, %r{esoil\.io/TERNLandscapes/RasterProductsAPI/Drill})
      .with(query: hash_including("COGPath" => Clients::CsiroSlgaClient::ATTRIBUTES[:smectite]))
      .to_return(status: 200, body: { value: 10.0 }.to_json, headers: { "Content-Type" => "application/json" })

    au_soil = SoilProfile.create!(
      source: "isric_soilgrids",
      mukey: "soilgrids:-36.712:144.315",
      map_unit_name: "ISRIC SoilGrids v2",
      component_name: "Kaolinitic Subsoil",
      max_clay_pct: 48.0,
      soil_ph: 5.1,
      cec: 9.5,
      organic_carbon: 6.0,
      latitude: -36.7120,
      longitude: 144.3150,
      horizons: [ { "hzname" => "Bt", "top_cm" => 30, "bottom_cm" => 60, "clay_pct" => 48.0, "ph" => 5.1, "cec_cmol_kg" => 9.5 } ]
    )

    slga_data = Clients::CsiroSlgaClient.lookup(lat: -36.7120, lng: 144.3150)
    assert_requested slga_stub, times: 1
    assert_in_delta 68.4, slga_data["kaolinite"], 0.1

    au_prior = Chemistry::GlobalClayMineralogyService.call(soil_profile: au_soil)
    assert_equal "CSIRO SLGA 90m Spectroscopic Clay Grid", au_prior.source_label
    assert_equal "1:1 Kaolinitic / Halloysitic", au_prior.dominant_clay_family
    assert_operator au_prior.fractions["kaolinite"], :>, au_prior.fractions["smectite"]

    # Nordic Glaciated Shield soil without empirical XRD renders [data-global-clay-mineralogy-card]
    nordic_soil = SoilProfile.create!(
      source: "isric_soilgrids",
      mukey: "soilgrids:60.632:23.518",
      map_unit_name: "ISRIC SoilGrids v2",
      component_name: "Glaciolacustrine Silty Clay",
      max_clay_pct: 42.0,
      soil_ph: 6.4,
      cec: 22.0,
      organic_carbon: 8.0,
      latitude: 60.6320,
      longitude: 23.5180,
      horizons: [ { "hzname" => "C", "top_cm" => 60, "bottom_cm" => 100, "clay_pct" => 42.0, "ph" => 6.4, "cec_cmol_kg" => 22.0 } ]
    )

    rendered = ApplicationController.render(
      partial: "samples/soil_profile_card",
      locals: { soil_profile: nordic_soil, nearby_xrd_assays: [] }
    )
    assert_includes rendered, "data-global-clay-mineralogy-card"
    assert_includes rendered, "Subsoil Clay-Mineralogy Prior"
    assert_includes rendered, "Illite–Chlorite Glacial Clay"
    assert_not_includes rendered, "Regional Soil XRD Mineralogy"
  ensure
    Rails.cache = original_cache
  end

  test "Track 9B & 9C: Tellus Ireland XRF & BC MINFILE CSVs import cleanly and /learn loads Hadong & Evje benchmarks" do
    tellus_csv = <<~CSV
      SITE_ID,LAT_WGS84,LONG_WGS84,ROCK_TYPE,XRFS_SiO2_pct,XRFS_Al2O3_pct,XRFS_Fe2O3_pct,XRFS_CaO_pct,XRFS_MgO_pct,XRFS_Na2O_pct,XRFS_K2O_pct,XRFS_TiO2_pct,XRFS_P2O5_pct,XRFS_MnO_pct,LOI_450_pct
      TELLUS-S-4012,53.3498,-6.2603,glacial_clay,60.4,17.8,5.9,1.8,1.9,0.9,2.9,0.85,0.14,0.08,7.33
    CSV
    tellus_res = Ingestion::InternationalCsvImporter.new(StringIO.new(tellus_csv), source: "gsi_tellus").call
    assert_equal 1, tellus_res.created
    tellus_row = ReferenceAssay.find_by!(source: "gsi_tellus", external_id: "TELLUS-S-4012")
    assert_in_delta 60.4, tellus_row.oxides["SiO2"], 0.2
    assert_includes tellus_row.citation_text, "Tellus"

    minfile_csv = <<~CSV
      MINFILE_NUMBER,PROPERTY_NAME,LATITUDE,LONGITUDE,COMMODITY_NAMES,SIGNIFICANT_MINERALS,DEPOSIT_TYPE,STATUS_DESC,MINING_DIVISION
      082LSE012,Okanagan Pegmatite Spar,50.2410,-119.2650,"Feldspar; Quartz","Microcline; Quartz",Pegmatite,Showing,Vernon
    CSV
    mf_res = Ingestion::MineralOccurrenceSeeder.call(StringIO.new(minfile_csv), default_source: "bc_minfile")
    assert_equal 1, mf_res.created
    mf_occ = MineralOccurrence.find_by!(source: "bc_minfile", external_id: "082LSE012")
    assert_equal "Okanagan Pegmatite Spar", mf_occ.name
    assert_includes mf_occ.commodities, "Feldspar"

    preset_keys = StudioSetting::REGION_PRESETS.map { |p| p[:key] }
    %w[nordics benelux south_korea].each { |k| assert_includes preset_keys, k }

    assert_difference -> { UserSample.count }, 2 do
      post import_learn_benchmark_path("hadong_halloysite_kr")
      assert_response :redirect
      post import_learn_benchmark_path("evje_glamsland_feldspar_no")
      assert_response :redirect
    end

    evje = UserSample.order(:id).last
    assert_includes evje.title, "Evje–Iveland"
    assert_in_delta 12.45, evje.latest_assay_result.oxides["K2O"], 0.2
  end
end
