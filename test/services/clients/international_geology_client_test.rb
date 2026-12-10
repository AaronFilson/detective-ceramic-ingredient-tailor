# frozen_string_literal: true

require "test_helper"

module Clients
  class InternationalGeologyClientTest < ActiveSupport::TestCase
    test "uk_coordinates? includes GB and Northern Ireland while excluding Dublin" do
      assert InternationalGeologyClient.uk_coordinates?(51.5072, -0.1276)  # London
      assert InternationalGeologyClient.uk_coordinates?(53.0027, -2.1794)  # Stoke-on-Trent
      assert InternationalGeologyClient.uk_coordinates?(50.3414, -4.7873)  # St Austell Cornwall
      assert InternationalGeologyClient.uk_coordinates?(51.4816, -3.1791)  # Cardiff
      assert InternationalGeologyClient.uk_coordinates?(55.9533, -3.1883)  # Edinburgh
      assert InternationalGeologyClient.uk_coordinates?(54.5973, -5.9301)  # Belfast

      assert_not InternationalGeologyClient.uk_coordinates?(53.3498, -6.2603) # Dublin
    end

    test "england_coordinates? includes England and excludes Scotland, Wales, Northern Ireland, and Dublin" do
      assert InternationalGeologyClient.england_coordinates?(51.5072, -0.1276) # London
      assert InternationalGeologyClient.england_coordinates?(53.0027, -2.1794) # Stoke
      assert InternationalGeologyClient.england_coordinates?(50.3414, -4.7873) # St Austell

      assert_not InternationalGeologyClient.england_coordinates?(55.9533, -3.1883) # Edinburgh
      assert_not InternationalGeologyClient.england_coordinates?(51.4816, -3.1791) # Cardiff
      assert_not InternationalGeologyClient.england_coordinates?(54.5973, -5.9301) # Belfast
      assert_not InternationalGeologyClient.england_coordinates?(53.3498, -6.2603) # Dublin
    end
  end
end
