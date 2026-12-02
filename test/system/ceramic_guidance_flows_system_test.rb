# frozen_string_literal: true

require "application_system_test_case"

class CeramicGuidanceFlowsSystemTest < ApplicationSystemTestCase
  setup do
    WebMock.reset!
    ReferenceAssay.delete_all
    MineralOccurrence.delete_all
    GeologicUnit.delete_all
    SoilProfile.delete_all
  end

  test "dug up path walks from start through DIY checks and hazards to lab finder" do
    visit root_path
    assert_text "Start with what you found"
    assert_no_text "Tacoma"

    within "[data-start-card='dug-up']" do
      select "clay / sticky subsoil", from: "material"
      select "pottery (clay body / handbuilding / wheel)", from: "use"
      click_button "See DIY Checks & Hazards"
    end

    assert_current_path %r{\A/dug-up}
    assert_text "Hazards to Avoid"
    assert_text "Physical Properties to Check Yourself"
    assert_text "Backyard & Urban Soils Frequently Carry Lead"

    click_link "Find Me a Lab to Get Chemistry"
    assert_current_path %r{\A/labs}
    assert_text "What to Ask the Lab For"
    assert_text "WSU Peter Hooper GeoAnalytical Lab"
  end

  test "find path walks from start to private property satellite view and known samples" do
    stub_request(:any, /macrostrat\.org|sdmdataaccess|soilgrids/).to_return(status: 404, body: "{}")

    ReferenceAssay.create!(
      source: "usgs_ngdb",
      external_id: "SYS-1",
      rock_type: "pegmatite",
      latitude: 35.60,
      longitude: -82.55,
      oxides: { "SiO2" => 73.1, "Al2O3" => 15.2, "K2O" => 5.4 }
    )

    visit root_path
    within "[data-start-card='find']" do
      select "rocks to make glaze", from: "target"
      click_button "Explore Area & Access Reality"
    end

    assert_current_path %r{\A/find}
    assert_text "Choose a location above to inspect your area"

    visit find_path(target: "rock_for_glaze", location_key: "asheville_nc")
    assert_text "Most Mapped Formations & Historical Samples Are on Private Land and Off-Limits"
    assert_selector "iframe[src*='maps.google.com/maps'][src*='t=k']"
    assert_text "Published Historical Samples in Your Area"
    assert_text "Pegmatite"
  end

  test "safety map gateway card explains false negatives and opens internal safety map" do
    visit root_path
    assert_text "Knowing a Clean Map Never Means Clean Soil"

    within "[data-safety-map-gateway-card]" do
      click_link "I Understand the Limits — Open Safety & Pollution Map"
    end

    assert_current_path %r{\A/safety-map}
    assert_text "0 Mapped Hazard Pins Does NOT Mean Clean or Food-Safe Soil"

    visit safety_map_path(location_key: "asheville_nc")
    assert_selector "[data-safety-map-workspace][data-controller='safety-map']"
    assert_text "Community Environmental Justice (PEDP EJAM)"
  end
end
