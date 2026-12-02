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

  test "renders private property warning, google maps satellite, regional samples, and occurrences for a chosen location" do
    stub_request(:any, /macrostrat\.org|sdmdataaccess|soilgrids/).to_return(status: 404, body: "{}")

    ReferenceAssay.create!(
      source: "usgs_ngdb",
      external_id: "FIND-1",
      rock_type: "granite",
      latitude: 35.60,
      longitude: -82.55,
      oxides: { "SiO2" => 71.2, "Al2O3" => 15.1, "Fe2O3" => 2.1, "CaO" => 1.4 }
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
      longitude: -82.06
    )

    get find_path(target: "rock_for_glaze", location_key: "asheville_nc")
    assert_response :success

    assert_select "[data-private-property-section]"
    assert_select "[data-safety-map-gateway-card] a[href*='/safety-map']"
    assert_select "iframe[src*='maps.google.com/maps'][src*='t=k'][src*='output=embed']"
    assert_select "a[href*='www.google.com/maps']"
    assert_select "[data-variability-callout]"
    assert_select "[data-sio2-not-measured-badge]"
    assert_select "[data-xrd-mineralogy-row]"
    assert_includes response.body, "49.3–71.2%"
    assert_not_includes response.body, "88.4%"
    assert_includes response.body, "Spruce Pine Feldspar Mine"
  end

  test "refresh_occurrences queries live MRDS and redirects back to find" do
    stub_request(:get, /mrdata\.usgs\.gov\/services\/mrds/)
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

    post refresh_find_occurrences_path, params: {
      target: "rock_for_glaze",
      lat: "35.5951",
      lng: "-82.5515",
      location_label: "Asheville, North Carolina, USA",
      location_key: "asheville_nc"
    }
    assert_redirected_to find_path(
      target: "rock_for_glaze",
      lat: 35.5951,
      lng: -82.5515,
      location_label: "Asheville, North Carolina, USA",
      location_key: "asheville_nc"
    )
    assert MineralOccurrence.exists?(source: "usgs_mrds", external_id: "99101")
  end
end
