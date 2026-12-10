# frozen_string_literal: true

module Guidance
  # Empirical no-UMF starter blend presets for wild clays, wood ash, and crushed rocks.
  class BlendPresets
    LINE_PRESETS = [
      {
        key: "clay_wood_ash",
        label: "Wild Clay + Washed Wood Ash (Cone 6–10)",
        material_a: "Wild Clay (80–100 mesh)",
        material_b: "Washed Wood Ash",
        steps: 6,
        batch_g: 50,
        note: "Classic wild slip-to-ash ladder. Expect refractory matte near 100% clay and fluid green/amber ash runs near 60–100% ash — use deep catch cookies on the high-ash half."
      },
      {
        key: "rock_whiting",
        label: "Crushed Granite/Basalt + Whiting (Cone 6–10)",
        material_a: "Crushed Local Rock (120+ mesh)",
        material_b: "Whiting (CaCO3)",
        steps: 6,
        batch_g: 50,
        note: "Tests how much calcium flux an igneous rock needs to melt cleanly. Above 40% whiting usually turns stony matte or crusty."
      },
      {
        key: "clay_base_glaze",
        label: "Wild Clay + Known Base Glaze (0–100%)",
        material_a: "Wild Clay (80–100 mesh)",
        material_b: "Trusted Clear Base Glaze",
        steps: 6,
        batch_g: 50,
        note: "Safest way to learn what color, iron speckle, and stiffness a local clay adds without risking an unknown solo melt."
      },
      {
        key: "clay_temper",
        label: "Sticky Wild Clay + Sand/Grog Temper",
        material_a: "Sticky Wild Clay (dry wt)",
        material_b: "Clean Quartz Sand / Fine Grog",
        steps: 5,
        batch_g: 100,
        note: "Use 0% to 40% sand/grog steps (or adjust batch) to test drying crack elimination — note that 75–100% sand will not cohere."
      }
    ].map(&:freeze).freeze

    TRIAXIAL_PRESETS = [
      {
        key: "clay_ash_feldspar",
        label: "Classic Wild Triad (Wild Clay + Washed Wood Ash + Feldspar/Whiting)",
        corner_a: "Wild Clay (100 mesh)",
        corner_b: "Washed Wood Ash",
        corner_c: "Feldspar or Nepheline Syenite",
        points: 15,
        batch_g: 40,
        note: "The quintessential place-based glaze triad. Corner B (high ash) is the most fluid; Corner A/C stays stiffer. Seat vertical tiles inside alumina-washed catch cookies."
      },
      {
        key: "rock_clay_whiting",
        label: "Local Rock Triad (Crushed Rock + Wild Clay + Whiting)",
        corner_a: "Crushed Local Rock (120+ mesh)",
        corner_b: "Wild Clay (80–100 mesh)",
        corner_c: "Whiting / Dolomite",
        points: 10,
        batch_g: 40,
        note: "Maps glassy vs. satin-matte zones for granite, rhyolite, or basalt with local clay as the alumina/suspension partner."
      }
    ].map(&:freeze).freeze

    def self.all
      { line: LINE_PRESETS, triaxial: TRIAXIAL_PRESETS }
    end
  end
end
