# frozen_string_literal: true

require "test_helper"

class LabsControllerTest < ActionDispatch::IntegrationTest
  test "renders lab order guide, copyable email, and curated lab directory" do
    get labs_path(material: "clay", use: "pottery", location_key: "portland_or")
    assert_response :success

    assert_select "[data-lab-order-guide]"
    assert_select "[data-lab-directory]"
    assert_includes response.body, "WSU Peter Hooper GeoAnalytical Lab"
    assert_includes response.body, "Sorted by distance from Portland, Oregon, USA"
  end

  test "filters labs by region and query" do
    get labs_path(region: "europe_uk", q: "stoke")
    assert_response :success

    assert_select "[data-lab-card='lucideon_stoke']"
    assert_select "[data-lab-card='wsu_geoanalytical']", count: 0
  end
end
