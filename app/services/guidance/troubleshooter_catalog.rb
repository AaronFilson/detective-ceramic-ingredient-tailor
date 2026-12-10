# frozen_string_literal: true

module Guidance
  # Empirical diagnostic reference for the most common wild-clay, wild-glaze,
  # and wood-ash studio failures — focused on actionable test fixes.
  class TroubleshooterCatalog
    Entry = Struct.new(
      :id,
      :category,
      :category_label,
      :symptom,
      :likely_causes,
      :confirming_check,
      :studio_fixes,
      :safety_note,
      keyword_init: true
    )

    ENTRIES = [
      Entry.new(
        id: "lime_popping",
        category: "clay_body",
        category_label: "Clay Body",
        symptom: "White craters pop off the pot days or weeks after firing",
        likely_causes: "Calcite, limestone, or shell fragments (>~80 mesh) decomposed to quicklime (CaO) in the kiln and slowly hydrated in humid air (CaO + H₂O → Ca(OH)₂), expanding and blowing out spalls.",
        confirming_check: "Vinegar fizz on dry raw clay lumps; white powdery pockets at the base of fired popouts.",
        studio_fixes: [
          "Wet-sieve raw slip thoroughly through 80–100 mesh to remove carbonate pebbles.",
          "Fire higher (if the body tolerates Cone 6+) so CaO reacts into calcium silicates, or test quenching fired test tiles in hot water right after unloading.",
          "If carbonate is finely disseminated and severe, pivot the material to a glaze flux instead of a clay body."
        ],
        safety_note: "Wear a P100 mask if dry-handling crushed clay; never dry-sand popped bisqueware."
      ),
      Entry.new(
        id: "bloating_black_core",
        category: "clay_body",
        category_label: "Clay Body",
        symptom: "Bubbles, swelling (bloating), or dark black/grey core inside broken bars",
        likely_causes: "Clay vitrified and sealed its surface before trapped humic organics, carbon, or fine pyrite finished burning out during bisque/firing.",
        confirming_check: "Snap a fired SHAB bar in half to inspect for a dark grey/black center or glassy gas blisters.",
        studio_fixes: [
          "Slow the bisque climb and add a 30–60 minute hold around 750–900 °C (Cone 016–010) with good kiln ventilation.",
          "Wet-sieve through 60–80 mesh to remove rootlets and coarse organic debris.",
          "Open the body with 10–20% clean quartz sand or grog, or drop the top firing cone by 2–4 cones."
        ],
        safety_note: "Ensure exterior kiln venting if pyrite/sulfides off-gas SO₂ during oxidation."
      ),
      Entry.new(
        id: "drying_cracks_shrinkage",
        category: "clay_body",
        category_label: "Clay Body",
        symptom: "Test bars curl, warp, or crack while drying (drying shrinkage > 7.5–8%)",
        likely_causes: "Expansive smectite/bentonite clay fraction or ultra-fine particle size holding excess water of plasticity.",
        confirming_check: "10 cm drying shrinkage bar > 7.5–8% dry shrinkage and/or greasy sticky coil feel.",
        studio_fixes: [
          "Blend 15–30% fine grog, crushed fired shards, or clean silica sand (20–60 mesh) to open the body.",
          "Blend 25–50% with a leaner stoneware, ball clay, or kaolin to dilute expansive clay minerals.",
          "Dry test pieces slowly under loose plastic on plaster or drywall."
        ],
        safety_note: "Wet-mix sand or grog whenever possible; wear a P100 mask when handling dry silica/grog."
      ),
      Entry.new(
        id: "short_non_plastic",
        category: "clay_body",
        category_label: "Clay Body",
        symptom: "Clay feels silty/crumbly and tears on the coil loop bend",
        likely_causes: "High silt, rock flour, or fine sand relative to true clay platelets (common in glacial tills, loess, and sandy creek deposits).",
        confirming_check: "Pencil-thick coil cracks immediately when bent around two fingers; jar test shows thick fast-settling silt layer.",
        studio_fixes: [
          "Levigate: slake to a thin watery slip, let heavy sand/silt settle 1–3 minutes, and decant the suspended clay fraction into a clean bucket.",
          "Amend with 15–30% commercial ball clay or 2–5% bentonite (wet-slaked) to restore workability.",
          "Use the raw silty earth as a throwing/handbuilding slip glaze instead of forcing it as a solo clay body."
        ],
        safety_note: nil
      ),
      Entry.new(
        id: "unexpected_melt",
        category: "clay_body",
        category_label: "Clay Body → Slip Glaze Pivot",
        symptom: "Clay test bar slumped, foamed, or melted flat at Cone 6",
        likely_causes: "High natural iron, calcium, magnesium, or alkali fluxes make the material a fusible earthenware or natural slip glaze (like Albany or Alberta Slip).",
        confirming_check: "Cone 06 bar is intact earthenware, while Cone 6 bar inside the catch bowl turned glassy or slumped.",
        studio_fixes: [
          "Fire the clay as red/brown earthenware at Cone 06–02 rather than mid-fire stoneware.",
          "Pivot to wild glaze! Sieve 80–100 mesh and run a Line Blend in Studio Tools with 10–50% washed wood ash, whiting, or feldspar to turn it into a glossy or satin slip glaze."
        ],
        safety_note: "Always fire unknown cone steps inside a deep alumina-washed bisque catch bowl."
      ),
      Entry.new(
        id: "soluble_scumming",
        category: "clay_body",
        category_label: "Clay Body",
        symptom: "Fuzzy white crust on bone-dry clay or permanent pale haze after firing",
        likely_causes: "Soluble sulfate or chloride salts (common in arid soils, marine clays, or gypsiferous shales) wicking to the surface as water evaporates.",
        confirming_check: "White fuzz appears on high edges/tips during slow drying and does not wipe away cleanly after firing.",
        studio_fixes: [
          "Wash and decant the clay once or twice with clean water to rinse away soluble salts before dewatering.",
          "Avoid adding barium carbonate unless you work in a dedicated ventilated raw-chemical hood."
        ],
        safety_note: "Barium carbonate (traditionally used to precipitate sulfates) is acutely toxic by ingestion and inhalation; water-washing is far safer for studio wild clay."
      ),
      Entry.new(
        id: "dry_unmelted_glaze",
        category: "wild_glaze",
        category_label: "Wild Glaze",
        symptom: "Crushed rock or clay glaze stayed dry, matte, gritty, or sintered",
        likely_causes: "Insufficient flux (CaO/K₂O/Na₂O) for your kiln cone, or rock particles were too coarse (>80 mesh) to react.",
        confirming_check: "Surface feels like sandpaper or dry bisque after firing; unmelted speckles remain.",
        studio_fixes: [
          "Thermal-shock (calcine to ~600–800 °C and quench in water) and wet-ball-mill rock to 120–200 mesh.",
          "Run a 6-step Line Blend with 10–40% whiting, washed wood ash, dolomite, or a clear commercial frit/flux.",
          "Test at a higher cone (e.g., Cone 10 reduction/wood vs. Cone 6 electric)."
        ],
        safety_note: "Never dry-grind quartz or granite rocks — wet-mill and wear P100 PPE when handling dry powders."
      ),
      Entry.new(
        id: "runny_shelf_melt",
        category: "wild_glaze",
        category_label: "Wild Glaze",
        symptom: "Wild glaze ran off vertical test tile and pooled into the catch cookie",
        likely_causes: "Too much calcium/alkali flux (high ash, basalt, or limestone corners) and too little silica/alumina stiffener.",
        confirming_check: "Thick glaze beads/drips off the bottom of a vertical tile into the alumina-washed catch bowl.",
        studio_fixes: [
          "Add 10–30% local clay, EPK kaolin, or ball clay (adds Al₂O₃ to stiffen melt) and/or 10–20% silica.",
          "In a Triaxial Blend, move away from the high-ash/whiting corner toward the clay + silica edge.",
          "Apply thinner and leave a wider 8–10 mm bare foot on vertical test tiles."
        ],
        safety_note: "Keep every wild glaze test tile seated inside a deep alumina-washed catch cookie."
      ),
      Entry.new(
        id: "crazing_shivering",
        category: "wild_glaze",
        category_label: "Wild Glaze",
        symptom: "Fine crackle network (crazing) OR sharp glaze flakes popping off rims (shivering)",
        likely_causes: "Thermal expansion (COE) mismatch: crazing = glaze expands/contracts more than clay (high Na₂O/K₂O/ash); shivering = clay is high in free quartz/silica and squeezes glaze off sharp edges.",
        confirming_check: "Crazing shows spiderweb cracks (ink rubs in); shivering lifts razor-sharp glaze slivers off rims/handles.",
        studio_fixes: [
          "To fix crazing: increase silica (10–15%), shift flux from soda/potash toward MgO (talc/dolomite) or Li₂O, or sieve finer.",
          "To fix shivering (common on sandy wild clays!): reduce free silica in the glaze, add high-expansion flux (wood ash, nepheline syenite, soda frit), or sieve coarse sand out of the clay body."
        ],
        safety_note: "Shivered glaze flakes are razor-sharp and unsafe on functional rims; crazed wild glazes fail food-contact durability."
      ),
      Entry.new(
        id: "caustic_ash_bucket",
        category: "wood_ash",
        category_label: "Wood Ash",
        symptom: "Wood ash glaze gels, hard-pans like concrete, bubbles, or stings skin",
        likely_causes: "Unwashed wood ash forms caustic potassium/sodium hydroxide (pH 11–13) and soluble salts that recrystallize in the bucket and irritate skin.",
        confirming_check: "Slippery/soapy feel on gloved fingers, pH strip 11–13, crusting crystals on dried rim.",
        studio_fixes: [
          "Wash ash 3–5 times with water (decanting brown alkaline water) until wash water is near neutral/clear.",
          "Add 0.2–0.5% CMC gum or 1–2% bentonite to prevent hard-panning and cracking on bisque tiles."
        ],
        safety_note: "Wear chemical-resistant gloves and goggles for all unwashed ash handling; verify wood was 100% untreated natural firewood (never CCA/painted lumber)."
      )
    ].freeze

    CATEGORIES = [
      [ "all", "All Symptoms" ],
      [ "clay_body", "Clay Body" ],
      [ "wild_glaze", "Wild Glaze" ],
      [ "wood_ash", "Wood Ash" ]
    ].freeze

    def self.all
      ENTRIES
    end
  end
end
