# frozen_string_literal: true

require "test_helper"

class SafetyMapControllerTest < ActionDispatch::IntegrationTest
  setup do
    WebMock.reset!
    Rails.cache.clear
    MineralOccurrence.delete_all
  end

  test "renders false-negative level-setting banner and location prompt when no coordinates are given" do
    get safety_map_path
    assert_response :success

    assert_select "[data-false-negative-banner]"
    assert_select "[data-safety-map-location-prompt]"
    assert_select "[data-safety-map-workspace]", count: 0
    assert_includes response.body, "0 Mapped Hazard Pins Does NOT Mean Clean or Food-Safe Soil"
  end

  test "renders internal Leaflet safety map workspace for a chosen location" do
    get safety_map_path(location_key: "asheville_nc", material: "clay", use: "pottery")
    assert_response :success

    assert_select "[data-false-negative-banner]"
    assert_select "[data-safety-map-workspace]"
    assert_select "[data-controller='safety-map']"
    assert_select "script[src='/vendor/leaflet/leaflet.js']"
    assert_select "script[src*='unpkg.com']", count: 0
    assert_select "a[href*='www.google.com/maps']"
    assert_includes response.body, "Asheville, North Carolina, USA"
    assert_includes response.body, "Community Environmental Justice (PEDP EJAM)"
  end

  test "overlay_data returns normalized sites, registry status, PEDP EJ indicators, and dynamic alerts" do
    stub_request(:get, %r{services\.arcgis\.com/.*/Cleanups_in_my_Community_Sites/FeatureServer/0/query})
      .to_return(
        status: 200,
        body: {
          type: "FeatureCollection",
          features: [
            {
              type: "Feature",
              geometry: { type: "Point", coordinates: [ -82.5580, 35.5990 ] },
              properties: { PRIMARY_NAME: "Riverbend Solvent Cleanup", MAP_SYMBOL_CODE: "FS", SF_SITE_ID: "0400099" }
            }
          ]
        }.to_json,
        headers: { "Content-Type" => "application/json" }
      )

    stub_request(:get, %r{mrdata\.usgs\.gov/services/mrds})
      .to_return(status: 200, body: "<wfs:FeatureCollection xmlns:wfs='http://www.opengis.net/wfs'/>", headers: { "Content-Type" => "text/xml" })

    stub_request(:post, "https://overpass-api.de/api/interpreter")
      .to_return(status: 200, body: { elements: [] }.to_json, headers: { "Content-Type" => "application/json" })

    stub_request(:post, "https://api.ejanalysis.com/data")
      .to_return(
        status: 200,
        body: {
          results_overall: {
            "pctpre1960" => 0.61,
            "pctile.pctpre1960" => 88
          }
        }.to_json,
        headers: { "Content-Type" => "application/json" }
      )

    get safety_map_overlay_data_path(lat: 35.5951, lng: -82.5515, radius_km: 5, material: "clay", use: "pottery")
    assert_response :success

    json = JSON.parse(response.body)
    assert_equal 1, json["sites"].size
    assert_equal "Riverbend Solvent Cleanup", json["sites"].first["name"]
    assert_equal "ok", json.dig("ej", "status")
    assert_equal 1, json.dig("ej", "elevated_count")
    assert_equal 2, json["alerts"].size
  end

  test "overlay_data returns 422 when coordinates are missing or invalid" do
    get safety_map_overlay_data_path(lat: "not-a-num", lng: "-82.5")
    assert_response :unprocessable_entity
  end
end
