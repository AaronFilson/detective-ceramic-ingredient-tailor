# frozen_string_literal: true

require "test_helper"

module Guidance
  class GeologyGlossaryTest < ActiveSupport::TestCase
    test "translates lithology and soil mineralogy terms into non-predictive ceramic hints" do
      assert_match(/iron\/calcium/i, GeologyGlossary.hint_for("basalt"))
      assert_match(/swelling clay/i, GeologyGlossary.hint_for("smectitic"))
      assert_match(/10× loupe/i, GeologyGlossary.hint_for("serpentinite"))
      assert_nil GeologyGlossary.hint_for("unknown_rock_xyz")
    end
  end
end
