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

    test "us_coordinates? identifies US bounds and excludes Canada, Europe, and Asia" do
      assert Directory.us_coordinates?(45.5152, -122.6784) # Portland
      assert Directory.us_coordinates?(48.7519, -122.4787) # Bellingham
      assert Directory.us_coordinates?(44.9778, -93.2650)  # Minneapolis
      assert Directory.us_coordinates?(42.3314, -83.0458)  # Detroit
      assert Directory.us_coordinates?(41.9164, -83.3977)  # Monroe MI
      assert Directory.us_coordinates?(42.8864, -78.8784)  # Buffalo
      assert Directory.us_coordinates?(44.4759, -73.2121)  # Burlington VT
      assert Directory.us_coordinates?(61.2181, -149.9003) # Anchorage
      assert Directory.us_coordinates?(21.3069, -157.8583) # Honolulu

      assert_not Directory.us_coordinates?(49.2827, -123.1207) # Vancouver BC
      assert_not Directory.us_coordinates?(48.4284, -123.3656) # Victoria BC
      assert_not Directory.us_coordinates?(43.6532, -79.3832)  # Toronto ON
      assert_not Directory.us_coordinates?(42.3149, -83.0364)  # Windsor ON
      assert_not Directory.us_coordinates?(45.4215, -75.6972)  # Ottawa ON
      assert_not Directory.us_coordinates?(45.5017, -73.5673)  # Montreal QC
      assert_not Directory.us_coordinates?(44.6488, -63.5752)  # Halifax NS
      assert_not Directory.us_coordinates?(51.0447, -114.0719) # Calgary AB
      assert_not Directory.us_coordinates?(53.0027, -2.1794)   # Stoke UK
      assert_not Directory.us_coordinates?(35.0116, 135.7681)  # Kyoto JP
    end

    test "haversine_km computes approximate distance between Portland and Seattle" do
      km = Directory.haversine_km(45.5152, -122.6784, 47.6062, -122.3321)
      assert_in_delta 234.0, km, 10.0
    end
  end
end
