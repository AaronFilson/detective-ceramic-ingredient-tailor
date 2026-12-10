# frozen_string_literal: true

require "test_helper"

module Clients
  class EnvironmentalHazardClientTest < ActiveSupport::TestCase
    setup do
      WebMock.reset!
      Rails.cache.clear
    end

    test "queries US EPA CIMC, USGS MRDS WFS XML, and OSM Overpass, parses real fields, and sorts by distance" do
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
                  MAP_SYMBOL_CODE: "FS",
                  SF_SITE_ID: "0400001",
                  FD_NPL_STATUS_NAME: "Final NPL",
                  LOCATION_ADDRESS: "100 River Rd",
                  CITY_NAME: "Asheville",
                  STATE_CODE: "NC",
                  CAT_NAME: "Upper French Broad",
                  URL: "https://cumulis.epa.gov/supercpad/cursites/csitinfo.cfm?id=0400001"
                }
              },
              {
                type: "Feature",
                geometry: { type: "Point", coordinates: [ -82.5535, 35.5961 ] },
                properties: {
                  PRIMARY_NAME: "Old Tannery Lot",
                  MAP_SYMBOL_CODE: "B",
                  BF_PROPERTY_ID: 13396,
                  BF_READY_FOR_REUSE_IND: "N",
                  URL: "javascript:alert(1)"
                }
              },
              {
                type: "Feature",
                geometry: { type: "Point", coordinates: [ -82.5650, 35.6020 ] },
                properties: {
                  PRIMARY_NAME: "Corner Fuel Tank Release",
                  LUST_RELEASE_ID: "LUST-88",
                  UST_STATUS: "Open",
                  UST_SUBSTANCE: "Gasoline",
                  REPOW_REF_URL: "https://cimc.epa.gov/ords/cimc/f?p=CIMC:REPOWER:::::P33_REF:88"
                }
              }
            ]
          }.to_json,
          headers: { "Content-Type" => "application/json" }
        )

      mrds_xml = <<~XML
        <?xml version="1.0" encoding="UTF-8"?>
        <wfs:FeatureCollection xmlns:wfs="http://www.opengis.net/wfs" xmlns:gml="http://www.opengis.net/gml" xmlns:ms="http://mapserver.gis.umn.edu/mapserver">
          <gml:featureMember>
            <ms:mrds-high fid="mrds-high.101">
              <ms:geometry>
                <gml:Point srsName="EPSG:4326"><gml:coordinates>-82.5700,35.6100</gml:coordinates></gml:Point>
              </ms:geometry>
              <ms:dep_id>10126908</ms:dep_id>
              <ms:site_name>Craggy Lead-Arsenic Mine</ms:site_name>
              <ms:dev_stat>Past Producer</ms:dev_stat>
              <ms:code_list>PB AS PYR</ms:code_list>
            </ms:mrds-high>
          </gml:featureMember>
        </wfs:FeatureCollection>
      XML

      stub_request(:get, %r{mrdata\.usgs\.gov/services/mrds})
        .to_return(status: 200, body: mrds_xml, headers: { "Content-Type" => "text/xml" })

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

      assert_equal 5, result.sites.size
      assert_equal "Old Tannery Lot", result.sites.first[:name]
      assert_nil result.sites.first[:external_url]
      assert_equal "brownfield", result.sites.first[:category]
      assert_equal "Assessment / cleanup", result.sites.first[:status]

      superfund = result.sites.find { |s| s[:name] == "Asheville Plating Works" }
      assert_equal "superfund", superfund[:category]
      assert_equal "danger", superfund[:severity]
      assert_equal "Final NPL", superfund[:status]
      assert_includes superfund[:details], "Upper French Broad"
      assert_match(%r{\Ahttps://cumulis\.epa\.gov}, superfund[:external_url])

      lust = result.sites.find { |s| s[:name] == "Corner Fuel Tank Release" }
      assert_equal "ust_release", lust[:category]
      assert_includes lust[:details], "Gasoline"
      assert_match(%r{\Ahttps://cimc\.epa\.gov}, lust[:external_url])

      mrds = result.sites.find { |s| s[:name] == "Craggy Lead-Arsenic Mine" }
      assert_equal "usgs_mrds", mrds[:source]
      assert_equal "danger", mrds[:severity]
      assert_equal "Past Producer", mrds[:status]
      assert_includes mrds[:details], "Lead"
      assert_equal "https://mrdata.usgs.gov/mrds/show-mrds.php?dep_id=10126908", mrds[:external_url]

      assert_equal %w[epa_cimc usgs_mrds osm_overpass], result.sources_checked.map { |s| s[:key] }
      assert result.sources_checked.all? { |s| s[:status] == "ok" }
    end

    test "queries UK Environment Agency Historic Landfills WFS live fields and handles Overpass outage gracefully" do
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
                  hld_ref: "EAHLD23951",
                  site_name: "Stoke Clay Pit Tip",
                  site_add: "Werrington Road, Stoke On Trent",
                  special: "Yes",
                  industrial: "Yes",
                  household: "Yes",
                  firstinput: "1972-01-01Z",
                  lastinput: "1985-06-01Z",
                  licenced: "Yes"
                }
              }
            ]
          }.to_json,
          headers: { "Content-Type" => "application/json" }
        )

      stub_request(:post, "https://overpass-api.de/api/interpreter").to_return(status: 502, body: "Busy")
      stub_request(:post, "https://overpass.private.coffee/api/interpreter").to_return(status: 503, body: "Busy")
      stub_request(:post, "https://maps.mail.ru/osm/tools/overpass/api/interpreter").to_timeout

      result = EnvironmentalHazardClient.search_nearby(lat: 53.0027, lng: -2.1794, radius_km: 5.0, use_cache: false)

      assert_equal 1, result.sites.size
      site = result.sites.first
      assert_equal "Stoke Clay Pit Tip", site[:name]
      assert_equal "historic_landfill", site[:category]
      assert_equal "danger", site[:severity]
      assert_equal "Historic licensed tip", site[:status]
      assert_includes site[:details], "special/hazardous"
      assert_includes site[:details], "1972-01-01–1985-06-01"
      assert_includes site[:details], "Werrington Road"

      ea_status = result.sources_checked.find { |s| s[:key] == "uk_ea_landfill" }
      osm_status = result.sources_checked.find { |s| s[:key] == "osm_overpass" }
      assert_equal "ok", ea_status[:status]
      assert_equal "error", osm_status[:status]
      assert_match(/unavailable/i, osm_status[:message])
    end

    test "fails over to secondary Overpass mirror when primary returns 502" do
      stub_request(:post, "https://overpass-api.de/api/interpreter").to_return(status: 502, body: "Workers busy")
      stub_request(:post, "https://overpass.private.coffee/api/interpreter")
        .to_return(
          status: 200,
          body: {
            elements: [
              {
                type: "way",
                id: 555,
                center: { lat: 35.0150, lon: 135.7700 },
                tags: { man_made: "wastewater_plant", name: "Kamo Water Works" }
              }
            ]
          }.to_json,
          headers: { "Content-Type" => "application/json" }
        )

      result = EnvironmentalHazardClient.search_nearby(lat: 35.0116, lng: 135.7681, radius_km: 5.0, use_cache: false)

      assert_equal 1, result.sites.size
      assert_equal "Kamo Water Works", result.sites.first[:name]
      assert_equal "wastewater", result.sites.first[:category]
      assert_equal "ok", result.sources_checked.first[:status]
    end

    test "runs only Overpass outside US and UK" do
      stub_request(:post, "https://overpass-api.de/api/interpreter")
        .to_return(status: 200, body: { elements: [] }.to_json, headers: { "Content-Type" => "application/json" })

      result = EnvironmentalHazardClient.search_nearby(lat: 35.0116, lng: 135.7681, radius_km: 5.0, use_cache: false)

      assert_equal [], result.sites
      assert_equal [ "osm_overpass" ], result.sources_checked.map { |s| s[:key] }
      assert_equal "empty", result.sources_checked.first[:status]
    end

    test "marks UK EA landfills unsupported in Scotland/Wales and notes 5 km Overpass cap when radius > 5" do
      stub_request(:post, "https://overpass-api.de/api/interpreter")
        .to_return(status: 200, body: { elements: [] }.to_json, headers: { "Content-Type" => "application/json" })

      result = EnvironmentalHazardClient.search_nearby(lat: 55.9533, lng: -3.1883, radius_km: 10.0, use_cache: false)

      ea = result.sources_checked.find { |s| s[:key] == "uk_ea_landfill" }
      osm = result.sources_checked.find { |s| s[:key] == "osm_overpass" }
      assert_equal "unsupported", ea[:status]
      assert_match(/England only/i, ea[:message])
      assert_equal 5.0, osm[:effective_radius_km]
      assert_match(/Capped to 5 km/i, osm[:message])
    end
  end
end
