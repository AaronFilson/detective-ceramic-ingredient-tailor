# frozen_string_literal: true

require "test_helper"

class LocationsControllerTest < ActionDispatch::IntegrationTest
  setup do
    WebMock.reset!
    Rails.cache.clear
  end

  test "searches curated location directory" do
    get search_locations_path(q: "asheville"), as: :json
    assert_response :success

    body = JSON.parse(response.body)
    assert_equal "asheville_nc", body["results"].first["key"]
  end

  test "parses direct coordinate strings" do
    get search_locations_path(q: "45.5152, -122.6784"), as: :json
    assert_response :success

    body = JSON.parse(response.body)
    assert_equal "coordinates", body["results"].first["source"]
    assert_in_delta 45.5152, body["results"].first["lat"], 0.0001
  end

  test "queries Nominatim when remote=1" do
    stub_request(:get, /nominatim\.openstreetmap\.org\/search/)
      .to_return(
        status: 200,
        body: [
          {
            place_id: 777,
            name: "Sedona",
            lat: "34.8697",
            lon: "-111.7610",
            address: { town: "Sedona", state: "Arizona", country: "United States" }
          }
        ].to_json
      )

    get search_locations_path(q: "Sedona", remote: "1"), as: :json
    assert_response :success

    body = JSON.parse(response.body)
    assert body["results"].any? { |r| r["name"] == "Sedona" && r["source"] == "nominatim" }
  end
end
