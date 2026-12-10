# frozen_string_literal: true

require "test_helper"

class HomeControllerTest < ActionDispatch::IntegrationTest
  test "renders both starting points with no Tacoma starting point" do
    get root_path
    assert_response :success

    assert_select "[data-start-card='dug-up']"
    assert_select "[data-start-card='find']"
    assert_select "[data-safety-map-gateway-card] a[href*='/safety-map']"
    assert_includes response.body, "Knowing a Clean Map Never Means Clean Soil"
    assert_includes response.body, "I dug up"
    assert_includes response.body, "I want to find"
    assert_includes response.body, "Find Me a Lab"
    assert_select "a[href*='kilndesigner.glazecalcapp.com']", text: /Under Development/
    assert_select "footer a[href*='kilndesigner.glazecalcapp.com']", text: /Under Development/
    assert_not_includes response.body, "Tacoma"
    assert_not_includes response.body, "47.2529"
  end
end
