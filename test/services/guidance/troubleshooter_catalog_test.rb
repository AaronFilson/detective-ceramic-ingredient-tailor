# frozen_string_literal: true

require "test_helper"

module Guidance
  class TroubleshooterCatalogTest < ActiveSupport::TestCase
    test "provides diagnostic entries across clay body, wild glaze, and wood ash" do
      entries = TroubleshooterCatalog.all
      assert_equal 10, entries.size
      assert_includes entries.map(&:id), "lime_popping"
      assert_includes entries.map(&:id), "unexpected_melt"
      assert_includes entries.map(&:id), "crazing_shivering"
      assert_includes entries.map(&:id), "caustic_ash_bucket"
      assert entries.all? { |e| e.studio_fixes.any? }
    end
  end
end
