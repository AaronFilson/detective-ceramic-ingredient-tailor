# frozen_string_literal: true

require "test_helper"

module Guidance
  class LabDirectoryTest < ActiveSupport::TestCase
    test "search sorts labs by distance when coordinates are supplied" do
      # Coordinates near Stoke-on-Trent, UK
      labs = LabDirectory.search(lat: 53.0027, lng: -2.1794)
      assert_equal "lucideon_stoke", labs.first[:key]
      assert labs.first[:distance_km] < 5.0
    end

    test "search filters by region and query" do
      uk_labs = LabDirectory.search(region: "europe_uk", query: "bgs")
      assert_equal [ "bgs_keyworth" ], uk_labs.map { |l| l[:key] }
    end

    test "what_to_order separates fusion major oxides from separate acid-digest volatile heavy metals" do
      guide = LabDirectory.what_to_order(material: "clay", use: "pottery")
      assert_match(/borate fusion/i, guide[:why_fusion])
      assert_match(/volatilize arsenic, lead, cadmium/i, guide[:heavy_metal_note])
      assert_match(/SEPARATE aqua-regia or 4-acid ICP-MS/i, guide[:heavy_metal_note])
      assert_match(/LOI/, guide[:email_template])
      assert_match(/≤60 °C/, guide[:xrd_tip])
    end

    test "sample_prep_steps warns on 60C XRD drying and cross-border soil quarantine" do
      steps = LabDirectory.sample_prep_steps(material: "clay")
      joined = steps.join(" ")
      assert_match(/≤60 °C/, joined)
      assert_match(/international borders/i, joined)
    end

    test "expanded directory covers US East/CA, Eastern Australia, Continental EU, and Japan with single_sample_only filter" do
      assert_equal 26, LabDirectory::LABS.size

      sydney_labs = LabDirectory.search(lat: -33.8688, lng: 151.2093, single_sample_only: true)
      assert_equal "uow_geoanalytical_nsw", sydney_labs.first[:key]

      asia_labs = LabDirectory.search(region: "asia")
      assert_equal [ "aist_chubu_nagoya_jp" ], asia_labs.map { |l| l[:key] }

      single_only = LabDirectory.search(single_sample_only: true)
      assert single_only.all? { |l| l[:single_sample_friendly] }
      assert_not_includes single_only.map { |l| l[:key] }, "als_reno"
    end
  end
end
