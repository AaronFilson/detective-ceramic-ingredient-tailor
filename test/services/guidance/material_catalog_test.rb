# frozen_string_literal: true

require "test_helper"

module Guidance
  class MaterialCatalogTest < ActiveSupport::TestCase
    test "normalizes dug_up material and use with safe defaults" do
      assert_equal "rock", MaterialCatalog.normalize_dug_up_material("ROCK")
      assert_equal "clay", MaterialCatalog.normalize_dug_up_material("unknown_thing")
      assert_equal "glaze", MaterialCatalog.normalize_dug_up_use("glaze")
      assert_equal "pottery", MaterialCatalog.normalize_dug_up_use("")
    end

    test "normalizes find targets and maps them to material/use pairs" do
      assert_equal "rock_for_glaze", MaterialCatalog.normalize_find_target("rock_for_glaze")
      assert_equal "clay_for_pottery", MaterialCatalog.normalize_find_target("bogus")

      info = MaterialCatalog.find_target_info("rock_for_glaze")
      assert_equal "rock", info[:material]
      assert_equal "glaze", info[:use]
      assert_equal false, info[:include_soil]
    end
  end
end
