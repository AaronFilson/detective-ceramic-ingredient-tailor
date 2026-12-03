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

      food_alert = alerts.find { |a| a.category == "Food Safety" }
      assert_match(/ASTM C738/i, food_alert.detail)
      assert_match(/commercial food-safe liner glaze/i, food_alert.action)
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

    test "adds mapped environmental site and PEDP EJ alerts when passed optional safety overlay context" do
      ej = Clients::PedpEjscreenClient::Result.new(
        status: "ok",
        indicators: [
          { key: "lead_paint", label: "Pre-1960 Housing (Lead Paint Risk)", us_percentile: 86, elevated: true }
        ],
        elevated_count: 1
      )

      alerts = HazardAdvisor.call(
        material: "clay",
        use: "pottery",
        path: :find,
        nearby_environmental_sites: [
          {
            name: "Old Smelter Site",
            category: "superfund",
            category_label: "EPA Superfund / NPL",
            severity: "danger",
            distance_km: 1.2
          }
        ],
        ej_summary: ej
      )

      env_alert = alerts.find { |a| a.category == "Mapped Environmental & Cleanup Sites" }
      ej_alert = alerts.find { |a| a.category == "Community Environmental Screening (PEDP EJAM)" }

      assert_not_nil env_alert
      assert_equal :danger, env_alert.severity
      assert_match(/Old Smelter Site/, env_alert.detail)

      assert_not_nil ej_alert
      assert_equal :warning, ej_alert.severity
      assert_match(/Pre-1960 housing/i, ej_alert.detail)
    end
  end
end
