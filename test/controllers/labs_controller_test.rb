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

  test "filters labs by region, query, and single-sample friendly flag" do
    get labs_path(region: "europe_uk", q: "stoke")
    assert_response :success

    assert_select "[data-lab-card='lucideon_stoke']"
    assert_select "[data-lab-card='wsu_geoanalytical']", count: 0

    get labs_path(single_sample: "1")
    assert_response :success
    assert_select "[data-lab-card='hamilton_analytical_ny']"
    assert_select "[data-lab-card='als_reno']", count: 0

    get labs_path(region: "asia")
    assert_response :success
    assert_select "[data-lab-card='aist_chubu_nagoya_jp']"
  end
end
