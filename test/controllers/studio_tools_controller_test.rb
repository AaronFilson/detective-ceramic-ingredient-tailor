# frozen_string_literal: true

require "test_helper"

class StudioToolsControllerTest < ActionDispatch::IntegrationTest
  test "renders all four empirical studio toolkits, GlazeCalc tie-in, and Kiln Designer tie-in" do
    get studio_tools_path(location_key: "portland_or", material: "clay", use: "glaze")
    assert_response :success

    assert_select "[data-shab-section]"
    assert_select "[data-blends-section]"
    assert_select "[data-troubleshooter-section]"
    assert_select "[data-xrf-normalizer-section]"
    assert_select "[data-firing-path-guide]"
    assert_includes response.body, "glazecalcapp.com"
    assert_includes response.body, "kilndesigner.glazecalcapp.com"
    assert_includes response.body, "Under Development"
    assert_not_includes response.body.downcase, "launching soon"
  end

  test "PWA manifest and service worker routes respond successfully" do
    get pwa_manifest_path
    assert_response :success
    manifest = JSON.parse(response.body)
    assert_equal "DCI Tailor", manifest["short_name"]

    get pwa_service_worker_path
    assert_response :success
    assert_includes response.body, "dci-tailor-v3"
    assert_includes response.body, "caches.match(url.pathname)"
  end
end
