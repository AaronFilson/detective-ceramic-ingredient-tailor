# frozen_string_literal: true

module Guidance
  # Practical studio health, property/environmental, and kiln safety advisories.
  # Regional geological/mineral cautions are strictly framed as area background
  # ("documented in your broader region — does NOT mean it is in your sample").
  class HazardAdvisor
    Alert = Struct.new(
      :severity,
      :category,
      :title,
      :detail,
      :action,
      keyword_init: true
    )

    ASBESTIFORM_PATTERN = /\b(asbestos|tremolite|actinolite|anthophyllite|chrysotile|crocidolite|amosite|serpentin|erionite)\w*\b/i
    SULFIDE_PATTERN = /\b(pyrite|chalcopyrite|galena|sphalerite|arsenopyrite|pyrrhotite|sulfide|sulphide|gypsum)\w*\b/i
    FLUORINE_PATTERN = /\b(fluorite|lepidolite|topaz|cryolite|fluorine)\w*\b/i
    BARIUM_PATTERN = /\b(barite|baryte|witherite|barium)\w*\b/i
    RADIOACTIVE_PATTERN = /\b(monazite|uraninite|pitchblende|carnotite|thorite|uranium|thorium)\w*\b/i

    def self.call(material:, use:, path: :dug_up, geologic_unit: nil, nearby_occurrences: [], nearby_environmental_sites: [], ej_summary: nil)
      new(
        material: material,
        use: use,
        path: path,
        geologic_unit: geologic_unit,
        nearby_occurrences: nearby_occurrences,
        nearby_environmental_sites: nearby_environmental_sites,
        ej_summary: ej_summary
      ).call
    end

    def initialize(material:, use:, path: :dug_up, geologic_unit: nil, nearby_occurrences: [], nearby_environmental_sites: [], ej_summary: nil)
      @material = MaterialCatalog.normalize_dug_up_material(material)
      @use = MaterialCatalog.normalize_dug_up_use(use)
      @path = path.to_sym
      @geologic_unit = geologic_unit
      @nearby_occurrences = Array(nearby_occurrences)
      @nearby_environmental_sites = Array(nearby_environmental_sites)
      @ej_summary = ej_summary
    end

    def call
      alerts = []

      if @path == :dug_up && %w[clay soil sand_silt other].include?(@material)
        alerts << Alert.new(
          severity: :danger,
          category: "Garden & Urban Soil Contamination",
          title: "Backyard & Urban Soils Frequently Carry Lead, Arsenic, or Industrial Fallout",
          detail: "Residential gardens, old orchard land, road ditches, and urban yards often contain legacy lead paint, arsenic pesticides, smelter fallout, treated-wood ash, or pet/septic runoff. Color and firing behavior do NOT reveal heavy metals.",
          action: "Never use backyard clay or soil on food-contact surfaces without laboratory composition testing (and environmental soil screening if near old buildings/roads)."
        )
      end

      if @material == "wood_ash"
        alerts << Alert.new(
          severity: :danger,
          category: "Chemical & Heavy-Metal Hazard",
          title: "Wood Ash Is Caustic (pH 11–13) — And Treated Wood Ash Is Toxic",
          detail: "Wet unwashed wood ash forms caustic potassium/sodium hydroxide lye that burns skin and eyes, and airborne dry ash is irritating and alkaline. Ash from painted, pressure-treated (CCA/ACQ), or pallet lumber concentrates arsenic, copper, chromium, and lead.",
          action: "Only use ash from clean, untreated natural firewood. Screen outdoors wearing a P100 dust mask and tight goggles, and wear chemical-resistant gloves whenever wetting or washing."
        )
      else
        alerts << Alert.new(
          severity: :danger,
          category: "Respirable Crystalline Silica (Silicosis)",
          title: "Always Process Wild Clay & Crushed Rock Wet — Wear P100 PPE",
          detail: "Dry grinding, dry sieving, and sweeping clay or quartz-bearing rock creates invisible respirable crystalline silica dust that causes permanent lung scarring (silicosis).",
          action: "Work wet (slaking, wet sieving, wet ball-milling), clean up with wet sponges, and wear a properly fitted NIOSH P100 respirator for any dry handling."
        )
      end

      if %w[rock other sand_silt].include?(@material)
        alerts << Alert.new(
          severity: :danger,
          category: "Asbestiform & Fibrous Mineral Hazard",
          title: "Never Crush Fibrous, Silky, or Needle-Like Rocks",
          detail: "Tremolite, actinolite, chrysotile (serpentinite), and fibrous zeolite (erionite) release carcinogenic fibers when hammered, sawed, or milled.",
          action: "Inspect unbroken stones with a 10× loupe first. Discard outdoors if fibrous, silky, or splintery — do not hammer or mill."
        )
      end

      if %w[rock other].include?(@material) || %w[glaze slip].include?(@use)
        alerts << Alert.new(
          severity: :warning,
          category: "Toxic Spars, Sulfide & Fluoride Kiln Fumes",
          title: "Screen Out Heavy Spars (SG ≥ 4.0), Galena, Sulfides, and Fluorite",
          detail: "Heavy white/pale spars (barite/witherite Ba, cerussite/anglesite Pb) and heavy metallic lead-grey cubes (galena PbS) are toxic in glazes; sulfides (pyrite/chalcopyrite) emit corrosive SO₂ gas; fluorite/lepidolite release hydrofluoric (HF) gas that etches kiln bricks and elements.",
          action: "Run the Archimedes Specific Gravity check (reject SG ≥ 4.0), streak test, and outdoor acid odor check before firing anything (and remember pyrite does not fizz or smell in cold HCl)."
        )
      end

      if %w[clay soil sand_silt other].include?(@material)
        alerts << Alert.new(
          severity: :warning,
          category: "Kiln Exhaust & Organics / Pyrite",
          title: "Slow Bisque & Exterior Exhaust for Organics, Carbon & Microscopic Sulfides",
          detail: "Wild clays and subsoils frequently contain rootlets, humic carbon, and fine disseminated pyrite that cause black coring, bloating, or irritating organic/sulfur fumes if fired too fast.",
          action: "Fire with proper exterior kiln ventilation and hold/slow through oxidation (roughly 700–950 °C / Cone 018–08) before vitrifying."
        )
      end

      alerts << Alert.new(
        severity: :warning,
        category: "Kiln Meltdown & Shelf Protection",
        title: "Unknown Wild Materials Can Liquefy Abruptly & Ruin Kiln Shelves",
        detail: "Natural clays and rocks often contain unpredictable calcium, iron, or alkali fluxes that foam or turn runny at much lower temperatures than expected.",
        action: "Always fire unknown test bars and melt cups inside a thick, deep bisque catcher bowl coated with alumina hydrate / EPK kiln wash."
      )

      alerts << Alert.new(
        severity: :warning,
        category: "Food Safety",
        title: "Not Food-Safe Without Verified Lab Chemistry, Durability & Leach Testing",
        detail: "DIY firing tests cannot detect trace arsenic, cadmium, lead, or barium, nor confirm whether a porous clay body (<2% boiling absorption target) is watertight. Beware the internet lemon-juice/vinegar myth: a 24-hour acid soak is a FAIL-ONLY screen — visible dulling proves instability, but passing visually does NOT prove low toxic-metal leaching (which requires ASTM C738 / FDA CPG 7117 laboratory acid-extraction).",
        action: "Use a verified commercial food-safe liner glaze on interior food-contact surfaces and keep untested wild slips/glazes on exterior surfaces or sculptural ware — unless you verify <2% absorption, lab chemistry, and ASTM C738 leach testing."
      )

      alerts.concat(regional_context_alerts)
      alerts.concat(environmental_site_alerts)
      alerts.concat(ej_burden_alerts)
      alerts
    end

    private

    def regional_context_alerts
      terms = []
      if @geologic_unit.present?
        terms << @geologic_unit.name.to_s
        terms << @geologic_unit.strat_name.to_s
        terms.concat(Array(@geologic_unit.lithology_terms))
      end
      @nearby_occurrences.each do |occ|
        terms << occ.name.to_s
        terms << occ.deposit_type.to_s
        terms.concat(Array(occ.commodities).map(&:to_s))
        terms.concat(Array(occ.minerals).map(&:to_s))
      end

      haystack = terms.join(" ")
      return [] if haystack.strip.empty?

      regional = []
      caveat = "Note: This is documented in your broader region — it does NOT mean it is in your specific sample, and its absence here does not guarantee your sample is hazard-free."

      if haystack.match?(ASBESTIFORM_PATTERN)
        regional << Alert.new(
          severity: :danger,
          category: "Regional Geologic Background",
          title: "Regional Records Mention Serpentine / Amphibole / Naturally Occurring Asbestos (NOA)",
          detail: "Nearby geologic units or mineral records reference serpentine, tremolite, or amphibole-group minerals. In ultramafic regions, Naturally Occurring Asbestos (NOA) can occur in residual soils and clays as well as rocks. #{caveat}",
          action: "Use extra caution with dry soil/clay dust and inspect any rock fragments with a 10× loupe before disturbing or collecting."
        )
      end

      if haystack.match?(SULFIDE_PATTERN)
        regional << Alert.new(
          severity: :info,
          category: "Regional Geologic Background",
          title: "Regional Records Mention Sulfide or Sulfate Minerals",
          detail: "Nearby records list pyrite, sulfides, or gypsum. #{caveat}",
          action: "Watch for brassy crystals, greenish-black streaks, rotten-egg odors under acid, or delayed kiln sulfur fumes."
        )
      end

      if haystack.match?(BARIUM_PATTERN) || haystack.match?(FLUORINE_PATTERN) || haystack.match?(RADIOACTIVE_PATTERN)
        regional << Alert.new(
          severity: :info,
          category: "Regional Geologic Background",
          title: "Regional Records Mention Accessory Barite, Fluorite, or REE/NORM Minerals",
          detail: "Nearby mineral localities include accessory barite/witherite, fluorite/lepidolite, or monazite/uranium-thorium occurrences. #{caveat}",
          action: "Check Specific Gravity (reject SG ≥ 4.0) and order trace/minor elements (separate acid-digestion ICP-MS) if sending samples to a lab."
        )
      end

      regional
    end

    def environmental_site_alerts
      sites = @nearby_environmental_sites.select { |s| s.is_a?(Hash) }
      return [] if sites.empty?

      within_5km = sites.select { |s| s[:distance_km].nil? || s[:distance_km].to_f <= 5.0 }
      relevant = within_5km.any? ? within_5km : sites
      high_priority = relevant.any? { |s| s[:severity].to_s == "danger" || (s[:distance_km] && s[:distance_km].to_f <= 2.0) }

      closest_summary = relevant.first(3).map do |s|
        dist = s[:distance_km] ? "#{s[:distance_km].to_f.round(1)} km" : "nearby"
        "#{s[:name]} (#{s[:category_label] || s[:category]}, #{dist})"
      end.join("; ")

      [
        Alert.new(
          severity: high_priority ? :danger : :warning,
          category: "Mapped Environmental & Cleanup Sites",
          title: "#{relevant.size} Documented Cleanup, Landfill, or Industrial Site(s) Mapped Nearby",
          detail: "Public environmental registries show documented sites near this coordinate: #{closest_summary}. Remember that mapped registries are incomplete — absence of a pin on unmapped parcels does NOT mean soil is uncontaminated.",
          action: "Do not collect clay or surface soil near Superfund, brownfield, historic landfill, smelter, or mine-tailings sites. Require full lab trace-metal testing (Pb, As, Cd, Cr, Ba, Hg) before any studio or food-contact use."
        )
      ]
    end

    def ej_burden_alerts
      return [] unless @ej_summary.present?

      status = @ej_summary.respond_to?(:status) ? @ej_summary.status : @ej_summary[:status]
      return [] unless status.to_s == "ok"

      indicators = Array(@ej_summary.respond_to?(:indicators) ? @ej_summary.indicators : @ej_summary[:indicators])
      elevated = indicators.select { |ind| ind[:elevated] }
      return [] if elevated.empty?

      summary = elevated.map do |ind|
        pct = ind[:us_percentile] ? "#{ind[:us_percentile]}th US %ile" : "elevated"
        "#{ind[:label]} (#{pct})"
      end.join("; ")

      lead_paint_elevated = elevated.any? { |ind| ind[:key].to_s == "lead_paint" }
      lead_note = if lead_paint_elevated
        " Pre-1960 housing density is elevated here, which strongly raises residential exterior lead-paint soil contamination risk."
      else
        ""
      end

      [
        Alert.new(
          severity: :warning,
          category: "Community Environmental Screening (PEDP EJAM)",
          title: "#{elevated.size} Elevated Environmental Burden Indicator(s) in 1-Mile Area",
          detail: "PEDP EJAM / EJScreen Archive block-group data flags elevated scores (>=75th–80th US percentile) for: #{summary}.#{lead_note} Block-group averages cannot verify or clear an individual yard.",
          action: "Treat shallow yard and urban clays as potentially contaminated; order an environmental trace-metal panel (EPA 6010/6020 or ICP-MS) at a testing lab before using for functional ware."
        )
      ]
    end
  end
end
