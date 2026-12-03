# frozen_string_literal: true

require "test_helper"

class FindControllerTest < ActionDispatch::IntegrationTest
  setup do
    WebMock.reset!
    ReferenceAssay.delete_all
    MineralOccurrence.delete_all
    GeologicUnit.delete_all
    SoilProfile.delete_all
  end

  test "prompts for location when none is provided while showing target checks and hazards" do
    get find_path(target: "rock_for_glaze")
    assert_response :success

    assert_select "[data-location-prompt]"
    assert_select "[data-hazards-section]"
    assert_select "[data-physical-checks-section]"
    assert_select "[data-private-property-section]", count: 0
  end

  test "renders private property warning, google maps satellite, soil horizons, trace elements, and occurrences for a chosen location" do
    stub_request(:any, /macrostrat\.org|sdmdataaccess|soilgrids/).to_return(status: 404, body: "{}")

    SoilProfile.create!(
      mukey: "NC-001",
      component_name: "Evard Clay Loam",
      max_clay_pct: 38.0,
      max_plasticity_index: 16.5,
      linear_extensibility_pct: 6.4,
      taxminalogy: "kaolinitic",
      max_caco3_pct: 0.0,
      latitude: 35.5951,
      longitude: -82.5515,
      horizons: [
        { "hzname" => "Ap", "top_cm" => 0, "bottom_cm" => 18, "clay_pct" => 18, "silt_pct" => 34, "sand_pct" => 48 },
        { "hzname" => "Bt1", "top_cm" => 18, "bottom_cm" => 75, "clay_pct" => 38, "silt_pct" => 30, "sand_pct" => 32 }
      ]
    )

    ReferenceAssay.create!(
      source: "usgs_ngdb",
      external_id: "FIND-1",
      rock_type: "granite",
      latitude: 35.60,
      longitude: -82.55,
      oxides: { "SiO2" => 71.2, "Al2O3" => 15.1, "Fe2O3" => 2.1, "CaO" => 1.4, "TiO2" => 0.3 },
      minor_oxides: { "Li2O" => 0.12 },
      trace_elements_ppm: { "Ba" => 520, "Pb" => 18 }
    )
    ReferenceAssay.create!(
      source: "usgs_ngdb",
      external_id: "FIND-2",
      rock_type: "amphibolite",
      latitude: 35.62,
      longitude: -82.50,
      oxides: { "SiO2" => 49.3, "Al2O3" => 14.8, "Fe2O3" => 11.4, "CaO" => 9.8 }
    )
    ReferenceAssay.create!(
      source: "usgs_ds801",
      external_id: "FIND-DS801",
      rock_type: "c_horizon_soil",
      latitude: 35.61,
      longitude: -82.52,
      oxides: { "SiO2" => 88.4, "Al2O3" => 8.2, "Fe2O3" => 2.5, "LOI" => 3.0 },
      xrd_mineralogy: { "quartz" => 68.0, "kaolinite" => 14.0 },
      raw_metadata: { "sio2_estimated" => true }
    )

    MineralOccurrence.create!(
      source: "usgs_mrds",
      external_id: "MRDS-NC-1",
      name: "Spruce Pine Feldspar Mine",
      commodities: %w[Feldspar Mica Quartz],
      latitude: 35.91,
      longitude: -82.06,
      raw_metadata: { "ceramic_role" => "Primary alkali feldspar flux source" }
    )

    get find_path(target: "rock_for_glaze", location_key: "asheville_nc")
    assert_response :success

    assert_select "[data-private-property-section]"
    assert_select "[data-safety-map-gateway-card] a[href*='/safety-map']"
    assert_select "iframe[src*='maps.google.com/maps'][src*='t=k'][src*='output=embed']"
    assert_select "a[href*='www.google.com/maps']"
    assert_select "[data-variability-callout]"
    assert_select "[data-minor-oxides-row]"
    assert_select "[data-trace-elements-row]"
    assert_select "[data-ceramic-role]"
    assert_includes response.body, "49.3–71.2%"
    assert_not_includes response.body, "88.4%"
    assert_includes response.body, "Spruce Pine Feldspar Mine"
    assert_includes response.body, "Primary alkali feldspar flux source"

    get find_path(target: "clay_for_pottery", location_key: "asheville_nc")
    assert_response :success
    assert_select "[data-soil-horizons-table]"
    assert_select "[data-sio2-not-measured-badge]"
    assert_select "[data-xrd-mineralogy-row]"
    assert_includes response.body, "Plasticity Index: 16.5"
    assert_includes response.body, "Shrink-swell (LEP): 6.4% (High)"
  end

  test "retains regional NOA/sulfide hazard alerts even when nearby occurrence is partitioned out of target list" do
    stub_request(:any, /macrostrat\.org|sdmdataaccess|soilgrids/).to_return(status: 404, body: "{}")

    MineralOccurrence.create!(
      source: "usgs_mrds",
      external_id: "MRDS-NOA-1",
      name: "Twin Sisters Serpentine & Asbestos Prospect",
      commodities: %w[Asbestos],
      minerals: %w[Tremolite Chrysotile],
      latitude: 48.75,
      longitude: -122.45
    )

    get find_path(target: "clay_for_pottery", location_key: "bellingham_wa")
    assert_response :success
    assert_select "[data-other-occurrences-disclosure]"
    assert_includes response.body, "Naturally Occurring Asbestos (NOA)"
  end

  test "refresh_occurrences enqueues MineralOccurrenceLookupJob and refresh_status reports completion" do
    memory_cache = ActiveSupport::Cache::MemoryStore.new
    orig_cache = Rails.cache
    Rails.cache = memory_cache

    stub_request(:get, %r{mrdata\.usgs\.gov/services/mrds})
      .to_return(
        status: 200,
        body: {
          type: "FeatureCollection",
          features: [
            {
              type: "Feature",
              geometry: { type: "Point", coordinates: [ -82.55, 35.60 ] },
              properties: { dep_id: "99101", site_name: "Blue Ridge Quartz Prospect", commod1: "Quartz" }
            }
          ]
        }.to_json,
        headers: { "Content-Type" => "application/json" }
      )

    perform_enqueued_jobs do
      post refresh_find_occurrences_path, params: {
        target: "rock_for_glaze",
        lat: "35.5951",
        lng: "-82.5515",
        location_label: "Asheville, North Carolina, USA",
        location_key: "asheville_nc"
      }, headers: { "Accept" => "application/json" }

      assert_response :accepted
      payload = JSON.parse(response.body)
      assert_equal "queued", payload["status"]
      assert payload["token"].present?
      assert MineralOccurrence.exists?(source: "usgs_mrds", external_id: "99101")

      get payload["status_url"]
      assert_response :success
      status_payload = JSON.parse(response.body)
      assert_equal "completed", status_payload["status"]
      assert_equal 1, status_payload["count"]
    end
  ensure
    Rails.cache = orig_cache if orig_cache
  end
end
