# frozen_string_literal: true

require "test_helper"

module Clients
  class NominatimClientTest < ActiveSupport::TestCase
    setup do
      WebMock.reset!
      Rails.cache.clear
    end

    test "returns normalized place entries from Nominatim JSON" do
      stub_request(:get, "https://nominatim.openstreetmap.org/search")
        .with(query: hash_including("q" => "Bellingham", "format" => "jsonv2"))
        .to_return(
          status: 200,
          body: [
            {
              place_id: 12345,
              name: "Bellingham",
              lat: "48.7544",
              lon: "-122.4788",
              address: { city: "Bellingham", state: "Washington", country: "United States" }
            }
          ].to_json,
          headers: { "Content-Type" => "application/json" }
        )

      results = NominatimClient.search("Bellingham")
      assert_equal 1, results.size
      assert_equal "Bellingham", results.first[:name]
      assert_equal "Washington", results.first[:region]
      assert_in_delta 48.7544, results.first[:lat], 0.0001
      assert_equal "nominatim", results.first[:source]
    end

    test "returns empty array on network timeout or HTTP error" do
      stub_request(:get, /nominatim\.openstreetmap\.org\/search/).to_timeout

      assert_equal [], NominatimClient.search("Nowhereville")
    end
  end
end
