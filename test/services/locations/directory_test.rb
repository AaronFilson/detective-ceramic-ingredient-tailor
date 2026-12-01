# frozen_string_literal: true

require "test_helper"

module Locations
  class DirectoryTest < ActiveSupport::TestCase
    test "directory does not contain Tacoma as a starting point and includes global cities" do
      keys = Directory.all.map { |e| e[:key] }
      assert_not_includes keys, "tacoma_wa"
      assert_includes keys, "portland_or"
      assert_includes keys, "stoke_uk"
      assert_includes keys, "kyoto_jp"
    end

    test "search filters case-insensitively across city, region, and country" do
      matches = Directory.search("cornwall")
      assert_equal [ "st_austell_uk" ], matches.map { |m| m[:key] }

      canada_matches = Directory.search("canada")
      assert canada_matches.size >= 4
    end

    test "parse_coordinates handles comma or space separated coordinates and rejects out-of-bounds" do
      assert_equal [ 45.5152, -122.6784 ], Directory.parse_coordinates("45.5152, -122.6784")
      assert_equal [ -37.8136, 144.9631 ], Directory.parse_coordinates("-37.8136 144.9631")
      assert_nil Directory.parse_coordinates("95.0, -122.0")
      assert_nil Directory.parse_coordinates("not coordinates")
    end

    test "us_coordinates? identifies US bounds and excludes Europe/Asia" do
      assert Directory.us_coordinates?(45.5152, -122.6784)
      assert Directory.us_coordinates?(61.2181, -149.9003)
      assert_not Directory.us_coordinates?(53.0027, -2.1794)
      assert_not Directory.us_coordinates?(35.0116, 135.7681)
    end

    test "haversine_km computes approximate distance between Portland and Seattle" do
      km = Directory.haversine_km(45.5152, -122.6784, 47.6062, -122.3321)
      assert_in_delta 234.0, km, 10.0
    end
  end
end
