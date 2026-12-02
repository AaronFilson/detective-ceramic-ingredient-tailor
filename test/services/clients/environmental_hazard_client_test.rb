# frozen_string_literal: true

require "test_helper"

module Clients
  class EnvironmentalHazardClientTest < ActiveSupport::TestCase
    setup do
      WebMock.reset!
      Rails.cache.clear
    end

    test "queries US EPA CIMC, USGS USMIN, and OSM Overpass, sanitizes URLs, and sorts by distance" do
      stub_request(:get, %r{services\.arcgis\.com/.*/Cleanups_in_my_Community_Sites/FeatureServer/0/query})
        .to_return(
          status: 200,
          body: {
            type: "FeatureCollection",
            features: [
              {
                type: "Feature",
                geometry: { type: "Point", coordinates: [ -82.5615, 35.6051 ] },
                properties: {
                  PRIMARY_NAME: "Asheville Plating Works",
                  SUPERFUND_FLAG: "Y",
                  CITY_NAME: "Asheville",
                  STATE_CODE: "NC",
                  URL: "https://cumulis.epa.gov/supercpad/cursites/csitinfo.cfm?id=0400001"
                }
              },
              {
                type: "Feature",
                geometry: { type: "Point", coordinates: [ -82.5535, 35.5961 ] },
                properties: {
                  PRIMARY_NAME: "Old Tannery Lot",
                  BROWNFIELDS_FLAG: "Y",
                  URL: "javascript:alert(1)"
                }
              }
            ]
          }.to_json,
          headers: { "Content-Type" => "application/json" }
        )

      stub_request(:get, %r{extract\.wr\.usgs\.gov/arcgis/rest/services/MineralsAndEnergy/USMIN/MapServer/0/query})
        .to_return(
          status: 200,
          body: {
            type: "FeatureCollection",
            features: [
              {
                type: "Feature",
                geometry: { type: "Point", coordinates: [ -82.5700, 35.6100 ] },
                properties: { FTR_NAME: "Craggy Creek Tailings", FTR_TYPE: "Tailings Pile" }
              }
            ]
          }.to_json,
          headers: { "Content-Type" => "application/json" }
        )

      stub_request(:post, "https://overpass-api.de/api/interpreter")
        .to_return(
          status: 200,
          body: {
            elements: [
              {
                type: "way",
                id: 9012,
                center: { lat: 35.5990, lon: -82.5550 },
                tags: { landuse: "landfill", name: "Buncombe Legacy Fill" }
              }
            ]
          }.to_json,
          headers: { "Content-Type" => "application/json" }
        )

      result = EnvironmentalHazardClient.search_nearby(lat: 35.5951, lng: -82.5515, radius_km: 5.0, use_cache: false)

      assert_equal 4, result.sites.size
      assert_equal "Old Tannery Lot", result.sites.first[:name]
      assert_nil result.sites.first[:external_url]
      assert_equal "brownfield", result.sites.first[:category]

      superfund = result.sites.find { |s| s[:name] == "Asheville Plating Works" }
      assert_equal "superfund", superfund[:category]
      assert_equal "danger", superfund[:severity]
      assert_match(%r{\Ahttps://cumulis\.epa\.gov}, superfund[:external_url])

      assert_equal %w[epa_cimc usgs_usmin osm_overpass], result.sources_checked.map { |s| s[:key] }
      assert result.sources_checked.all? { |s| s[:status] == "ok" }
    end

    test "queries UK Environment Agency Historic Landfills WFS polygon centroids and handles Overpass outage gracefully" do
      stub_request(:get, %r{environment\.data\.gov\.uk/spatialdata/historic-landfill/wfs})
        .to_return(
          status: 200,
          body: {
            type: "FeatureCollection",
            features: [
              {
                type: "Feature",
                geometry: {
                  type: "Polygon",
                  coordinates: [ [ [ -2.185, 53.001 ], [ -2.175, 53.001 ], [ -2.175, 53.005 ], [ -2.185, 53.005 ], [ -2.185, 53.001 ] ] ]
                },
                properties: {
                  site_name: "Stoke Clay Pit Tip",
                  site_ref: "EAHLD-101",
                  haz_waste: "true",
                  ind_waste: "true"
                }
              }
            ]
          }.to_json,
          headers: { "Content-Type" => "application/json" }
        )

      stub_request(:post, "https://overpass-api.de/api/interpreter").to_return(status: 503, body: "Busy")

      result = EnvironmentalHazardClient.search_nearby(lat: 53.0027, lng: -2.1794, radius_km: 5.0, use_cache: false)

      assert_equal 1, result.sites.size
      site = result.sites.first
      assert_equal "Stoke Clay Pit Tip", site[:name]
      assert_equal "historic_landfill", site[:category]
      assert_equal "danger", site[:severity]
      assert_includes site[:details], "hazardous"

      ea_status = result.sources_checked.find { |s| s[:key] == "uk_ea_landfill" }
      osm_status = result.sources_checked.find { |s| s[:key] == "osm_overpass" }
      assert_equal "ok", ea_status[:status]
      assert_equal "error", osm_status[:status]
      assert_match(/unavailable/i, osm_status[:message])
    end

    test "runs only Overpass outside US and UK" do
      stub_request(:post, "https://overpass-api.de/api/interpreter")
        .to_return(status: 200, body: { elements: [] }.to_json, headers: { "Content-Type" => "application/json" })

      result = EnvironmentalHazardClient.search_nearby(lat: 35.0116, lng: 135.7681, radius_km: 5.0, use_cache: false)

      assert_equal [], result.sites
      assert_equal [ "osm_overpass" ], result.sources_checked.map { |s| s[:key] }
      assert_equal "empty", result.sources_checked.first[:status]
    end
  end
end
