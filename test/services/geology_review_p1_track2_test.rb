# frozen_string_literal: true

require "test_helper"

class GeologyReviewP1Track2Test < ActiveSupport::TestCase
  TACOMA_LAT = 47.2529
  TACOMA_LNG = -122.4443
  GEO_FACTORY = RGeo::Cartesian.preferred_factory(srid: 4326)

  setup do
    WebMock.reset!
    ReferenceAssay.delete_all
    SoilProfile.delete_all
    GeologicUnit.delete_all
  end

  test "Tier 0 ST_Covers polygon matching respects batholith/fault contacts over closer across-fault rocks" do
    # Mapped granite pluton extending north-south on the east side of a fault (lng -122.45..-122.35)
    pluton_poly = RGeo::GeoJSON.decode(
      {
        "type" => "Polygon",
        "coordinates" => [ [
          [ -122.45, 47.20 ],
          [ -122.35, 47.20 ],
          [ -122.35, 47.38 ],
          [ -122.45, 47.38 ],
          [ -122.45, 47.20 ]
        ] ]
      },
      geo_factory: GEO_FACTORY
    )
    pluton = GeologicUnit.create!(
      macrostrat_id: 71001,
      name: "Index Granodiorite Pluton",
      strat_name: "Index Batholith",
      b_age_ma: 34.0,
      t_age_ma: 33.0,
      map_scale: "large",
      lithology: { "raw" => "Major:{granite, granodiorite}" },
      boundary: pluton_poly
    )

    # 3 granite assays inside the mapped pluton (4-9 km north along strike)
    in_unit_ids = [ 47.29, 47.32, 47.35 ].each_with_index.map do |lat, idx|
      create_assay!(
        external_id: "PLUTON-GR-#{idx}",
        rock_type: "granite",
        lat: lat,
        lng: -122.40,
        oxides: granite_oxides(sio2: 71.5 + idx)
      ).id
    end

    # 6 basalt & limestone assays only 1-2 km west across the fault (outside polygon!)
    6.times do |idx|
      create_assay!(
        external_id: "ACROSS-FAULT-#{idx}",
        rock_type: idx.even? ? "basalt" : "limestone",
        lat: 47.25 + (idx * 0.002),
        lng: -122.47,
        oxides: idx.even? ? basalt_oxides : limestone_oxides
      )
    end

    sample = UserSample.create!(
      title: "Fault-Bounded Granite Outcrop",
      material_category: :crushed_rock,
      latitude: 47.24,
      longitude: -122.42,
      geologic_unit: pluton
    )

    res = Inference::BaselineEstimatorService.call(sample)
    assert_equal :same_unit_polygon, res.strategy
    assert_equal in_unit_ids.sort, res.matched_assay_ids.sort
    assert_operator res.oxides["SiO2"], :>, 70.0
    assert_operator res.oxides["CaO"], :<, 3.0
  end

  test "Separates dolomite from limestone, serpentinite from basalt, and never pools incompatible rock families" do
    # 1. Dolomite (high MgO ~21%) vs Limestone (low MgO <1.5%)
    create_assay!(
      external_id: "DOL-GLOBAL-1",
      rock_type: "dolomite",
      lat: 48.5,
      lng: -117.5,
      oxides: {
        "SiO2" => 1.5, "Al2O3" => 0.4, "Fe2O3" => 0.3, "CaO" => 30.2,
        "MgO" => 21.4, "Na2O" => 0.05, "K2O" => 0.1, "TiO2" => 0.02,
        "P2O5" => 0.02, "MnO" => 0.01, "LOI" => 46.0
      }
    )
    6.times do |idx|
      create_assay!(
        external_id: "NEARBY-LIMESTONE-#{idx}",
        rock_type: "limestone",
        lat: TACOMA_LAT + (idx * 0.004),
        lng: TACOMA_LNG,
        oxides: limestone_oxides
      )
    end

    dolomite_unit = GeologicUnit.create!(
      macrostrat_id: 71002,
      name: "Metaline Dolostone",
      lithology: { "raw" => "dolomite, dolostone" }
    )
    dol_sample = UserSample.create!(
      title: "Crushed Dolomite Flux",
      material_category: :crushed_rock,
      latitude: TACOMA_LAT,
      longitude: TACOMA_LNG,
      geologic_unit: dolomite_unit
    )

    dol_res = Inference::BaselineEstimatorService.call(dol_sample)
    # Must match global dolomite (~21.4% MgO) rather than pooling the 6 local calcitic limestones (0.8% MgO)!
    assert_equal :lithology_global, dol_res.strategy
    assert_operator dol_res.oxides["MgO"], :>, 18.0

    # 2. Ultramafic serpentinite separated from basalt
    create_assay!(
      external_id: "SERP-GLOBAL-1",
      rock_type: "serpentinite",
      lat: 48.7,
      lng: -122.0,
      oxides: {
        "SiO2" => 40.5, "Al2O3" => 1.8, "Fe2O3" => 8.2, "CaO" => 0.6,
        "MgO" => 36.5, "Na2O" => 0.1, "K2O" => 0.05, "TiO2" => 0.05,
        "P2O5" => 0.02, "MnO" => 0.12, "LOI" => 12.06
      }
    )
    serp_unit = GeologicUnit.create!(
      macrostrat_id: 71003,
      name: "Twin Sisters Dunite-Serpentinite",
      lithology: { "raw" => "serpentinite, peridotite" }
    )
    serp_sample = UserSample.create!(
      title: "Twin Sisters Ultramafic",
      material_category: :crushed_rock,
      latitude: TACOMA_LAT,
      longitude: TACOMA_LNG,
      geologic_unit: serp_unit
    )
    serp_res = Inference::BaselineEstimatorService.call(serp_sample)
    assert_operator serp_res.oxides["MgO"], :>, 30.0
  end

  test "Spatial cell declustering & Kish n_eff prevent a 30-split drillhole cluster from drowning local outcrops or inflating confidence" do
    # 30 co-located drillhole splits at a single collar ~11 km north with low SiO2 = 50%
    30.times do |idx|
      create_assay!(
        external_id: "DRILL-COLLAR-#{idx}",
        rock_type: "glacial_clay",
        lat: TACOMA_LAT + 0.10 + (idx * 0.00002),
        lng: TACOMA_LNG + (idx * 0.00002),
        oxides: clay_oxides(sio2: 50.0, al2o3: 22.0, loi: 9.0)
      )
    end

    # Only the 30 single-collar splits first -> Kish/cell effective_n = 1 site
    collar_only_sample = UserSample.create!(
      title: "Collar-Only Check",
      material_category: :wild_clay,
      latitude: TACOMA_LAT + 0.09,
      longitude: TACOMA_LNG
    )
    collar_only_res = Inference::BaselineEstimatorService.call(collar_only_sample)

    # Now add 4 spatially independent outcrops 1-3 km from TACOMA_LAT with SiO2 = 66%
    4.times do |idx|
      create_assay!(
        external_id: "OUTCROP-#{idx}",
        rock_type: "glacial_clay",
        lat: TACOMA_LAT + ((idx + 1) * 0.008),
        lng: TACOMA_LNG + ((idx + 1) * 0.008),
        oxides: clay_oxides(sio2: 66.0, al2o3: 16.0, loi: 7.0)
      )
    end

    sample = UserSample.create!(
      title: "Declustered Local Clay",
      material_category: :wild_clay,
      latitude: TACOMA_LAT,
      longitude: TACOMA_LNG
    )
    res = Inference::BaselineEstimatorService.call(sample)

    # Unweighted median of 30x50% + 4x66% is 50.0%, but cell declustering + IDW keeps estimate near 66%!
    assert_in_delta 50.0, res.oxide_ranges["SiO2"]["median"], 0.1
    assert_operator res.oxides["SiO2"], :>, 63.0
    # 5 independent spatial cells achieve higher confidence than 30 splits in 1 collar cell
    assert_operator res.confidence_score, :>, collar_only_res.confidence_score
  end

  test "CoDA clr closure excludes unmeasured anhydrous LOI and uses P50 Rb for K/Rb pathfinder screening" do
    rb_series = [ 80.0, 110.0, 125.0, 195.0, 290.0 ] # P50 = 125, P75 = 195
    5.times do |idx|
      # First 3 rows are anhydrous GEOROC igneous exports (LOI = 0.0 unmeasured); last 2 have measured LOI = 6.5%
      is_anhydrous = idx < 3
      create_assay!(
        source: is_anhydrous ? "georoc" : "usgs_ds801",
        external_id: "CODA-MIX-#{idx}",
        rock_type: "kaolin_clay",
        lat: TACOMA_LAT + (idx * 0.005),
        lng: TACOMA_LNG,
        oxides: clay_oxides(sio2: 62.0, al2o3: 20.0, k2o: 3.2, loi: is_anhydrous ? 0.0 : 6.5),
        trace_elements_ppm: { "Rb" => rb_series[idx] }
      )
    end

    sample = UserSample.create!(
      title: "Granitic Residual Clay",
      material_category: :wild_clay,
      latitude: TACOMA_LAT,
      longitude: TACOMA_LNG
    )
    assay = Inference::SampleEstimatorService.call(sample)

    # LOI reflects measured 6.5% rows rather than unmeasured 0.0% GEOROC rows
    assert_operator assay.oxides["LOI"], :>, 5.5
    # Trace Rb preserves conservative P75 (~195 ppm), while K/Rb uses P50 Rb (~125 ppm -> K/Rb > 160, no false LCT alert)
    assert_operator assay.trace_elements_ppm["Rb"], :>, 170.0
    report = Chemistry::HazardScreenerService.call(assay_result: assay, user_sample: sample)
    assert_operator report.k_rb_ratio, :>, 160.0
    assert_not_includes report.alerts.map { |a| a[:code] }, "lct_pegmatite_pathfinder"
  end

  test "MacrostratClient ranks Quaternary surficial vs pre-Quaternary bedrock polygons by material_category and map scale" do
    geojson_body = {
      type: "FeatureCollection",
      features: [
        {
          type: "Feature",
          properties: {
            map_id: 81001,
            name: "Vashon Glacial Drift",
            strat_name: "Fraser Glaciation",
            age: "Pleistocene",
            b_age: 0.025,
            t_age: 0.012,
            scale: "large",
            source_id: 142,
            lith: "Major:{glacial till, clay}"
          },
          geometry: {
            type: "Polygon",
            coordinates: [ [
              [ -122.60, 47.15 ], [ -122.30, 47.15 ], [ -122.30, 47.35 ], [ -122.60, 47.35 ], [ -122.60, 47.15 ]
            ] ]
          }
        },
        {
          type: "Feature",
          properties: {
            map_id: 81002,
            name: "Crescent Formation Basalt",
            strat_name: "Crescent Formation",
            age: "Eocene",
            b_age: 52.0,
            t_age: 45.0,
            scale: "medium",
            source_id: 88,
            lith: "Major:{basalt, gabbro}"
          },
          geometry: {
            type: "Polygon",
            coordinates: [ [
              [ -122.50, 47.22 ], [ -122.40, 47.22 ], [ -122.40, 47.28 ], [ -122.50, 47.28 ], [ -122.50, 47.22 ]
            ] ]
          }
        }
      ]
    }.to_json

    stub = stub_request(:get, %r{\Ahttps://macrostrat\.org/api/v2/geologic_units/map})
      .with(query: { lat: TACOMA_LAT.to_s, lng: TACOMA_LNG.to_s, format: "geojson" })
      .to_return(status: 200, body: geojson_body, headers: { "Content-Type" => "application/json" })

    # wild_clay picks Quaternary Vashon Drift despite larger polygon area
    clay_unit = Clients::MacrostratClient.lookup(lat: TACOMA_LAT, lng: TACOMA_LNG, material_category: "wild_clay")
    assert_equal 81001, clay_unit.macrostrat_id
    assert_equal "large", clay_unit.map_scale
    assert_in_delta 0.012, clay_unit.t_age_ma.to_f, 0.001

    # crushed_rock at the exact same pin hits PostGIS cache (0 extra HTTP calls) and picks Eocene Crescent Basalt!
    rock_unit = Clients::MacrostratClient.lookup(lat: TACOMA_LAT, lng: TACOMA_LNG, material_category: "crushed_rock")
    assert_equal 81002, rock_unit.macrostrat_id
    assert_in_delta 52.0, rock_unit.b_age_ma.to_f, 0.01
    assert_requested stub, times: 1
  end

  test "UsdaSsurgoClient extracts taxminalogy, pmkind, LEP, and OC, and BaselineEstimatorService binds to single Bt horizon" do
    sda_body = {
      Table: [
        # Non-calcareous Bt claypan (0.0% CaCO3, 45% clay) overlying deep 120-160cm Ck caliche (11.0% CaCO3, 20% clay)
        [ "912345", "Palouse-like silt loam", "Palouse", "85", "Bt", "30", "90", "45.0", "26.0", "0.0",
          "smectitic", "15.0", "40.0", "36.0", "6.4", "1.5", "7.2", "loess", "basalt" ],
        [ "912345", "Palouse-like silt loam", "Palouse", "85", "Ck", "90", "160", "20.0", "9.0", "11.0",
          "smectitic", "35.0", "45.0", "16.0", "8.1", "0.3", "2.5", "loess", "basalt" ]
      ]
    }.to_json

    stub_request(:post, Clients::UsdaSsurgoClient::BASE_URL + Clients::UsdaSsurgoClient::ENDPOINT_PATH)
      .to_return(status: 200, body: sda_body, headers: { "Content-Type" => "application/json" })

    profile = Clients::UsdaSsurgoClient.lookup(lat: TACOMA_LAT, lng: TACOMA_LNG)
    assert_equal "smectitic", profile.taxminalogy
    assert_equal "loess", profile.parent_material_kind
    assert_equal "basalt", profile.parent_material_origin
    assert_in_delta 7.2, profile.linear_extensibility_pct.to_f, 0.01
    assert_in_delta 36.0, profile.cec.to_f, 0.01
    assert_in_delta 6.4, profile.soil_ph.to_f, 0.01
    assert_in_delta 8.7, profile.organic_carbon.to_f, 0.05

    card_html = ApplicationController.render(partial: "samples/soil_profile_card", locals: { soil_profile: profile })
    assert_includes card_html, "smectitic"
    assert_includes card_html, "7.2%"
    assert_includes card_html, "loess (basalt)"

    # BaselineEstimatorService uses Bt's 0.0% CaCO3 (no carbonate nudge!) while applying smectitic taxminalogy prior
    5.times do |idx|
      create_assay!(
        external_id: "PALOUSE-BASE-#{idx}",
        rock_type: "glacial_clay",
        lat: TACOMA_LAT + (idx * 0.004),
        lng: TACOMA_LNG,
        oxides: clay_oxides(sio2: 59.0, al2o3: 17.5, loi: 7.5)
      )
    end
    sample = UserSample.create!(
      title: "Palouse Bt Dig",
      material_category: :wild_clay,
      latitude: TACOMA_LAT,
      longitude: TACOMA_LNG,
      soil_profile: profile
    )
    res = Inference::BaselineEstimatorService.call(sample)
    assert_not res.reasoning_log.any? { |l| l.include?("CaCO3") }, "Should not apply deep Ck caliche CaCO3 to Bt claypan"
    assert res.reasoning_log.any? { |l| l.include?("mineralogy class 'smectitic'") }
  end

  test "FluvialCatchmentLookupJob fetches USGS NLDI upstream basin for US alluvial wild clay and skips non-US pins" do
    position_json = {
      type: "FeatureCollection",
      features: [
        {
          type: "Feature",
          properties: { identifier: "23989415", gnis_name: "Puyallup River" },
          geometry: { type: "Point", coordinates: [ -122.40, 47.20 ] }
        }
      ]
    }.to_json

    # Upstream catchment extends southeast toward Mt. Rainier (lng -122.42..-121.70, lat 46.80..47.25)
    basin_json = {
      type: "FeatureCollection",
      features: [
        {
          type: "Feature",
          properties: { comid: "23989415" },
          geometry: {
            type: "Polygon",
            coordinates: [ [
              [ -122.42, 46.80 ],
              [ -121.70, 46.80 ],
              [ -121.70, 47.25 ],
              [ -122.42, 47.25 ],
              [ -122.42, 46.80 ]
            ] ]
          }
        }
      ]
    }.to_json

    pos_stub = stub_request(:get, "https://api.water.usgs.gov/nldi/linked-data/comid/position")
      .with(query: { coords: "POINT(-122.400000 47.200000)" })
      .to_return(status: 200, body: position_json, headers: { "Content-Type" => "application/json" })
    basin_stub = stub_request(:get, "https://api.water.usgs.gov/nldi/linked-data/comid/23989415/basin")
      .to_return(status: 200, body: basin_json, headers: { "Content-Type" => "application/json" })

    # 3 upstream alluvial clay assays 25-35 km upstream inside Puyallup basin (high Al2O3 = 23%)
    [ 47.05, 46.98, 46.92 ].each_with_index do |lat, idx|
      create_assay!(
        external_id: "UPSTREAM-CLAY-#{idx}",
        rock_type: "alluvial_clay",
        lat: lat,
        lng: -122.10,
        oxides: clay_oxides(sio2: 56.0, al2o3: 23.0, loi: 8.5)
      )
    end
    # 5 clays in an unconnected watershed 8 km northwest (outside Puyallup basin, low Al2O3 = 13%)
    5.times do |idx|
      create_assay!(
        external_id: "OTHER-BASIN-#{idx}",
        rock_type: "alluvial_clay",
        lat: 47.28 + (idx * 0.004),
        lng: -122.52,
        oxides: clay_oxides(sio2: 68.0, al2o3: 13.0, loi: 5.5)
      )
    end

    alluvial_sample = UserSample.create!(
      title: "Puyallup River Floodplain Alluvial Clay",
      material_category: :wild_clay,
      latitude: 47.20,
      longitude: -122.40
    )

    basin = FluvialCatchmentLookupJob.perform_now(alluvial_sample.id)
    assert_not_nil basin
    assert_requested pos_stub, times: 1
    assert_requested basin_stub, times: 1

    alluvial_sample.reload
    assert_not_nil alluvial_sample.upstream_catchment
    assert_equal "23989415", alluvial_sample.catchment_metadata["comid"]
    assert_equal "Puyallup River", alluvial_sample.catchment_metadata["gnis_name"]

    est = alluvial_sample.latest_heuristic_assay_result
    assert_not_nil est
    assert est.reasoning_log.any? { |l| l.include?("Tier 0b hit") && l.include?("23989415") }
    assert_operator est.oxides["Al2O3"], :>, 21.0

    # Non-US alluvial clay (Mashiko, Japan) skips USGS NLDI and routes to MERIT-Hydro
    WebMock.reset!
    nldi_guard_stub = stub_request(:get, %r{api\.water\.usgs\.gov})
    merit_stub = stub_request(:get, %r{mghydro\.com/app/watershed_api})
      .to_return(status: 200, body: { type: "FeatureCollection", features: [] }.to_json, headers: { "Content-Type" => "application/json" })
    japan_sample = UserSample.create!(
      title: "Mashiko River Alluvial Clay",
      material_category: :wild_clay,
      latitude: 36.465,
      longitude: 140.096
    )
    assert_nil FluvialCatchmentLookupJob.perform_now(japan_sample.id)
    assert_not_requested nldi_guard_stub
    assert_requested merit_stub, times: 1
  end

  private

  def create_assay!(external_id:, rock_type:, lat:, lng:, oxides:, source: "usgs_ngdb", trace_elements_ppm: {})
    ReferenceAssay.create!(
      source: source,
      external_id: external_id,
      rock_type: rock_type,
      latitude: lat,
      longitude: lng,
      oxides: oxides,
      trace_elements_ppm: trace_elements_ppm
    )
  end

  def clay_oxides(sio2: 59.0, al2o3: 18.0, k2o: 2.5, loi: 7.5)
    rem = [ 100.0 - sio2 - al2o3 - k2o - loi, 2.0 ].max
    {
      "SiO2" => sio2, "Al2O3" => al2o3, "Fe2O3" => (rem * 0.45).round(2),
      "CaO" => (rem * 0.20).round(2), "MgO" => (rem * 0.15).round(2),
      "Na2O" => (rem * 0.12).round(2), "K2O" => k2o,
      "TiO2" => (rem * 0.06).round(2), "P2O5" => (rem * 0.01).round(2),
      "MnO" => (rem * 0.01).round(2), "LOI" => loi
    }
  end

  def granite_oxides(sio2: 72.0)
    {
      "SiO2" => sio2, "Al2O3" => 14.2, "Fe2O3" => 2.1, "CaO" => 1.6,
      "MgO" => 0.5, "Na2O" => 3.8, "K2O" => 4.6, "TiO2" => 0.3,
      "P2O5" => 0.08, "MnO" => 0.04, "LOI" => (100.0 - sio2 - 27.22).round(2)
    }
  end

  def basalt_oxides
    {
      "SiO2" => 50.5, "Al2O3" => 14.2, "Fe2O3" => 12.8, "CaO" => 9.4,
      "MgO" => 6.1, "Na2O" => 2.7, "K2O" => 1.0, "TiO2" => 2.1,
      "P2O5" => 0.3, "MnO" => 0.2, "LOI" => 0.7
    }
  end

  def limestone_oxides
    {
      "SiO2" => 3.2, "Al2O3" => 0.8, "Fe2O3" => 0.4, "CaO" => 52.6,
      "MgO" => 0.8, "Na2O" => 0.05, "K2O" => 0.15, "TiO2" => 0.05,
      "P2O5" => 0.03, "MnO" => 0.02, "LOI" => 41.9
    }
  end
end
