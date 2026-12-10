# frozen_string_literal: true

require "test_helper"

class DugUpControllerTest < ActionDispatch::IntegrationTest
  test "renders DIY physical checks, hazards, and direct lab handoff without guessing chemistry" do
    get dug_up_path(material: "clay", use: "pottery")
    assert_response :success

    assert_select "[data-no-guessing-banner]"
    assert_select "[data-safety-map-gateway-card] a[href*='/safety-map']"
    assert_select "[data-hazards-section]"
    assert_select "[data-caution-disclosure]"
    assert_select "[data-physical-checks-section]"
    assert_select "[data-shab-inline-calculator]"
    assert_select "[data-firing-path-guide]"
    assert_select "[data-kiln-designer-tiein] a[href*='kilndesigner.glazecalcapp.com']"
    assert_select "[data-kiln-designer-tiein]", text: /Under Development/
    assert_not_includes response.body, "Launching Soon"
    assert_select "[data-two-track-next-step] a[href*='/studio-tools']"
    assert_select "[data-lab-handoff-cta] a[href*='/labs']"
    assert_includes response.body, "Find Me a Lab to Get Chemistry"
    assert_not_includes response.body, "Unity Molecular Formula"
    assert_not_includes response.body, "Stull Chart"
  end

  test "accepts location key, uses natural wood ash phrasing, and passes location context to lab handoff link" do
    stub_request(:any, /macrostrat\.org/).to_return(status: 404, body: "{}")

    get dug_up_path(material: "rock", use: "glaze", location_key: "asheville_nc")
    assert_response :success

    assert_includes response.body, "Asheville, North Carolina, USA"
    assert_select "[data-sg-calculator]"
    assert_select "[data-lab-handoff-cta] a[href*='location_key=asheville_nc']"

    get dug_up_path(material: "wood_ash", use: "glaze")
    assert_response :success
    assert_includes response.body, "I collected"
    assert_not_includes response.body, "I dug up"
  end
end
