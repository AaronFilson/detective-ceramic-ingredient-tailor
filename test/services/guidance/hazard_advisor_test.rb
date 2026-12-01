# frozen_string_literal: true

require "test_helper"

module Guidance
  class HazardAdvisorTest < ActiveSupport::TestCase
    test "dug up garden clay highlights soil contamination, silica, kiln organics/pyrite, meltdown, and food safety" do
      alerts = HazardAdvisor.call(material: "clay", use: "pottery", path: :dug_up)
      categories = alerts.map(&:category)

      assert_includes categories, "Garden & Urban Soil Contamination"
      assert_includes categories, "Respirable Crystalline Silica (Silicosis)"
      assert_includes categories, "Kiln Exhaust & Organics / Pyrite"
      assert_includes categories, "Kiln Meltdown & Shelf Protection"
      assert_includes categories, "Food Safety"
    end

    test "does not call galena a white spar and customizes wood ash dust guidance" do
      rock_alerts = HazardAdvisor.call(material: "rock", use: "glaze", path: :dug_up)
      spar_alert = rock_alerts.find { |a| a.category == "Toxic Spars, Sulfide & Fluoride Kiln Fumes" }
      assert_match(/cerussite\/anglesite/i, spar_alert.detail)
      assert_match(/lead-grey cubes \(galena PbS\)/i, spar_alert.detail)

      ash_alerts = HazardAdvisor.call(material: "wood_ash", use: "glaze", path: :dug_up)
      assert_not_includes ash_alerts.map(&:category), "Respirable Crystalline Silica (Silicosis)"
    end

    test "elevates regional NOA/serpentine to danger even for clay and includes non-predictive caveat" do
      occ = MineralOccurrence.new(
        source: "usgs_mrds",
        name: "Serpentine & Pyrite Prospect",
        commodities: %w[Asbestos Pyrite],
        minerals: %w[Tremolite]
      )

      alerts = HazardAdvisor.call(
        material: "clay",
        use: "pottery",
        path: :find,
        nearby_occurrences: [ occ ]
      )

      regional_alerts = alerts.select { |a| a.category == "Regional Geologic Background" }
      assert regional_alerts.size >= 2
      assert_equal :danger, regional_alerts.first.severity
      assert_match(/Naturally Occurring Asbestos \(NOA\)/, regional_alerts.first.title)
      assert regional_alerts.all? { |a| a.detail.include?("does NOT mean it is in your specific sample") }
    end
  end
end
