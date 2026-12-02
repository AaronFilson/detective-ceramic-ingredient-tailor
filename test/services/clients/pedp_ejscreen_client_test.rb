# frozen_string_literal: true

require "test_helper"

module Clients
  class PedpEjscreenClientTest < ActiveSupport::TestCase
    setup do
      WebMock.reset!
      Rails.cache.clear
    end

    test "parses PEDP EJAM results_overall payload and flags elevated indicators" do
      stub_request(:post, "https://api.ejanalysis.com/data")
        .to_return(
          status: 200,
          body: {
            results_overall: {
              "pctpre1960" => 0.58,
              "pctile.pctpre1960" => 84,
              "proximity.npl" => 0.14,
              "pctile.proximity.npl" => 62,
              "proximity.tsdf" => 1.8,
              "pctile.proximity.tsdf" => 88,
              "ust" => 3.2,
              "pctile.ust" => 71
            }
          }.to_json,
          headers: { "Content-Type" => "application/json" }
        )

      result = PedpEjscreenClient.lookup(lat: 35.5951, lng: -82.5515, buffer_miles: 1.0, use_cache: false)

      assert_equal "ok", result.status
      assert_equal 2, result.elevated_count
      assert_equal "https://screening-tools.com/epa-ejscreen", result.portal_url
      assert_match(/api\.ejanalysis\.com\/report\?lat=35\.59510&lon=-82\.55150/, result.report_url)

      lead = result.indicators.find { |i| i[:key] == "lead_paint" }
      assert_equal "58%", lead[:display_value]
      assert_equal 84, lead[:us_percentile]
      assert lead[:elevated]

      npl = result.indicators.find { |i| i[:key] == "superfund" }
      assert_equal 62, npl[:us_percentile]
      assert_not npl[:elevated]
    end

    test "also supports legacy EJScreen alias keys and fractional percentiles" do
      stub_request(:post, "https://api.ejanalysis.com/data")
        .to_return(
          status: 200,
          body: [
            {
              "PRE1960PCT" => 0.45,
              "P_LDPNT" => 0.78,
              "PTSDF" => 2.1,
              "P_PTSDF" => 0.85
            }
          ].to_json,
          headers: { "Content-Type" => "application/json" }
        )

      result = PedpEjscreenClient.lookup(lat: 45.5152, lng: -122.6784, use_cache: false)
      assert_equal "ok", result.status
      assert_equal 2, result.elevated_count
      assert_equal 78, result.indicators.find { |i| i[:key] == "lead_paint" }[:us_percentile]
    end

    test "skips HTTP request outside the US" do
      result = PedpEjscreenClient.lookup(lat: 53.0027, lng: -2.1794)

      assert_equal "outside_us", result.status
      assert_equal [], result.indicators
      assert_not_requested(:post, "https://api.ejanalysis.com/data")
    end

    test "returns unavailable gracefully on timeout or server error" do
      stub_request(:post, "https://api.ejanalysis.com/data").to_timeout

      result = PedpEjscreenClient.lookup(lat: 35.5951, lng: -82.5515, use_cache: false)

      assert_equal "unavailable", result.status
      assert_equal [], result.indicators
      assert_match(/PEDP EJScreen mirror/i, result.message)
    end
  end
end
