# frozen_string_literal: true

require "test_helper"

module Guidance
  class PhysicalChecksAdvisorTest < ActiveSupport::TestCase
    test "clay for pottery includes jar settling, slaking, plasticity, vinegar, shrinkage, and ASTM C373 boiling absorption" do
      report = PhysicalChecksAdvisor.call(material: "clay", use: "pottery", path: :dug_up)
      ids = report.checks.map(&:id)

      assert_includes ids, "jar_settling"
      assert_includes ids, "slaking_sieving"
      assert_includes ids, "coil_plasticity"
      assert_includes ids, "vinegar_fizz"
      assert_includes ids, "drying_bar"
      assert_includes ids, "catcher_fire_absorption"
      assert_no_match(/SiO2.*wt%|UMF|Stull/i, report.summary)

      jar = report.checks.find { |c| c.id == "jar_settling" }
      assert_match(/flocculate/i, jar.stop_flag)
      assert_match(/soda ash|Darvan 7|hexametaphosphate/i, jar.tools)

      fire = report.checks.find { |c| c.id == "catcher_fire_absorption" }
      assert_match(/ASTM C373/i, fire.steps.join(" "))
      assert_match(/delayed lime-popping/i, fire.steps.join(" "))
      assert_equal :shab, fire.calculator

      dry_bar = report.checks.find { |c| c.id == "drying_bar" }
      assert_equal :drying_shrinkage, dry_bar.calculator
    end

    test "rock for glaze starts with fibrous check, uses vitrified streak plate, notes pyrite HCl limitation, and includes Archimedes SG calculator" do
      report = PhysicalChecksAdvisor.call(material: "rock", use: "glaze", path: :dug_up)
      assert_equal "fibrous_asbestos", report.checks.first.id

      sg_check = report.checks.find { |c| c.id == "archimedes_sg" }
      assert_not_nil sg_check
      assert_equal :archimedes_sg, sg_check.calculator
      assert_match(/W_displaced/, sg_check.steps.join(" "))

      streak = report.checks.find { |c| c.id == "bisque_streak" }
      assert_match(/VITRIFIED/i, streak.tools)

      acid = report.checks.find { |c| c.id == "rock_acid_fizz" }
      assert_match(/pyrite.*do NOT release H₂S/i, acid.steps.join(" "))
    end

    test "check titles carry no hardcoded step prefixes so view numbers sequentially" do
      report = PhysicalChecksAdvisor.call(material: "rock", use: "pottery", path: :dug_up)
      report.checks.each do |check|
        assert_no_match(/\A\d+\./, check.title)
      end
    end

    test "wood ash includes dry screen/magnet, caustic wash, and 50/50 clay starter blend check" do
      report = PhysicalChecksAdvisor.call(material: "wood_ash", use: "glaze", path: :dug_up)
      ids = report.checks.map(&:id)
      assert_includes ids, "ash_screen_magnet"
      assert_includes ids, "ash_wash"
      assert_includes ids, "ash_clay_starter_blend"
    end

    test "clay for slip includes terra sigillata option and rock for glaze includes thermal shock" do
      slip = PhysicalChecksAdvisor.call(material: "clay", use: "slip", path: :dug_up)
      assert_includes slip.checks.map(&:id), "terra_sigillata"

      rock = PhysicalChecksAdvisor.call(material: "rock", use: "glaze", path: :dug_up)
      melt = rock.checks.find { |c| c.id == "wet_crush_melt" }
      assert_match(/thermal-shock/i, melt.steps.join(" "))
      assert_match(/ball mill/i, melt.steps.join(" "))
    end
  end
end
