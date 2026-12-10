# frozen_string_literal: true

module Guidance
  # Returns practical DIY physical property tests tailored to what the user dug up
  # or wants to evaluate. Strictly avoids estimating chemical composition ("X could be Y").
  class PhysicalChecksAdvisor
    Check = Struct.new(
      :id,
      :title,
      :difficulty,
      :tools,
      :steps,
      :what_it_tells_you,
      :stop_flag,
      :calculator,
      keyword_init: true
    )

    Result = Struct.new(
      :material,
      :use,
      :summary,
      :why_diy_first,
      :checks,
      keyword_init: true
    )

    def self.call(material:, use:, path: :dug_up)
      new(material: material, use: use, path: path).call
    end

    def initialize(material:, use:, path: :dug_up)
      @material = MaterialCatalog.normalize_dug_up_material(material)
      @use = MaterialCatalog.normalize_dug_up_use(use)
      @path = path.to_sym
    end

    def call
      checks = select_checks
      Result.new(
        material: @material,
        use: @use,
        summary: build_summary,
        why_diy_first: build_why_diy_first,
        checks: checks
      )
    end

    private

    def build_summary
      mat_label = MaterialCatalog.dug_up_material_info(@material)[:short_label].downcase
      use_label = MaterialCatalog.dug_up_use_info(@use)[:short_label].downcase

      if @path == :find
        "Before collecting anything (with landowner permission), use these physical checks to verify workability, carbonate fizz, and obvious hazards — then run empirical cone/blend tests or send promising samples to a lab."
      else
        "Physical studio tests for your #{mat_label} (#{use_label} goal) show how the material behaves mechanically and in a test kiln, feeding straight into empirical SHAB/blend tests or optional lab analysis."
      end
    end

    def build_why_diy_first
      "Geological variability is high even across a single backyard or hillside. Physical checks cannot measure chemical oxides or heavy metals, " \
        "so treat them as a fast workability & hazard filter before empirical studio blend/cone testing (or sending a 100–200 g sample to a lab)."
    end

    def select_checks
      case @material
      when "wood_ash"
        wood_ash_checks
      when "rock"
        @use == "pottery" || @use == "grog" ? rock_body_grog_checks : rock_glaze_checks
      when "sand_silt"
        sand_silt_checks
      when "clay", "soil"
        if @use == "glaze" || @use == "slip"
          clay_glaze_slip_checks
        else
          clay_pottery_checks
        end
      else
        general_triage_checks
      end
    end

    def clay_pottery_checks
      [
        visual_and_organic_check,
        jar_settling_check,
        slaking_and_sieving_check(mesh: "40–80 mesh"),
        coil_plasticity_check,
        vinegar_carbonate_check,
        drying_shrinkage_bar_check,
        catcher_bowl_fire_and_absorption_check
      ]
    end

    def clay_glaze_slip_checks
      checks = [
        visual_and_organic_check,
        slaking_and_sieving_check(mesh: "80–100 mesh"),
        vinegar_carbonate_check,
        magnet_sweep_check,
        slip_or_melt_test_check
      ]
      checks << terra_sigillata_check if @material == "clay" && @use == "slip"
      checks
    end

    def rock_glaze_checks
      [
        fibrous_asbestiform_check,
        archimedes_sg_check,
        mohs_hardness_check,
        vitrified_streak_check,
        rock_acid_fizz_check,
        magnet_sweep_check,
        wet_crush_and_catcher_cup_melt_check
      ]
    end

    def rock_body_grog_checks
      [
        fibrous_asbestiform_check,
        archimedes_sg_check,
        rock_acid_fizz_check,
        magnet_sweep_check,
        grog_blend_bar_check
      ]
    end

    def sand_silt_checks
      [
        visual_and_organic_check,
        jar_settling_check,
        vinegar_carbonate_check,
        magnet_sweep_check,
        @use == "glaze" ? wet_crush_and_catcher_cup_melt_check : grog_blend_bar_check
      ]
    end

    def wood_ash_checks
      [
        ash_dry_screen_and_magnet_check,
        ash_alkali_wash_check,
        ash_washed_vs_unwashed_blend_check,
        slip_or_melt_test_check
      ]
    end

    def general_triage_checks
      [
        fibrous_asbestiform_check,
        visual_and_organic_check,
        vinegar_carbonate_check,
        magnet_sweep_check,
        jar_settling_check,
        catcher_bowl_fire_and_absorption_check
      ]
    end

    def visual_and_organic_check
      Check.new(
        id: "visual_organics",
        title: "Inspect Texture, Roots, Trash & Smell",
        difficulty: "5 min · Backyard",
        tools: "Trowel, clean bucket, gloved hands",
        steps: [
          "Dig below topsoil (typically 30–60 cm / 1–2 ft down where subsoil is cleaner, if permitted).",
          "Look for buried construction debris, paint chips, treated wood, slag, glass, or petroleum odor.",
          "Note color mottling, visible shiny mica flakes, or coarse shells/limestone pebbles."
        ],
        what_it_tells_you: "Separates clean subsoil clay/silt from disturbed urban fill that should not enter a studio.",
        stop_flag: "STOP if you see paint flakes, slag, ash fill, chemical odors, or treated lumber — garden fill often holds Pb/As/PAHs."
      )
    end

    def jar_settling_check
      Check.new(
        id: "jar_settling",
        title: "Mason-Jar Water Settling Test (Qualitative Sand vs. Silt vs. Clay)",
        difficulty: "10 min + 24 hr · Studio / Kitchen",
        tools: "Tall straight-sided clear jar (~15 cm tall), water, pinch of soda ash / Darvan 7 / Calgon (sodium hexametaphosphate)",
        steps: [
          "Fill jar ~1/3 with dry crumbled material, top up with clean water and a pinch of sodium carbonate (soda ash), Darvan 7, or sodium hexametaphosphate (Calgon) to disperse clay platelets (avoid dish soap — it foams and obscures readings).",
          "Shake hard for 1 minute and set on a level surface: coarse sand settles in ~45–60 seconds; fine silt settles over 2–6 hours; clay (<2 µm) stays cloudy for 24+ hours.",
          "Treat layer heights after 24 hours as a rough qualitative guide only: hydrated clay gels hold large pore volumes and look thicker than their true dry weight."
        ],
        what_it_tells_you: "Shows whether you have sandy loam or a genuinely fine clay-bearing deposit worth wet-sieving.",
        stop_flag: "Careful before discarding fast-clearing jars: high-salt, calcareous, or gypsiferous clays can flocculate and settle completely in <10 minutes. Rub the settled layer between your fingers — gritty means sand/silt, whereas slick and plastic means flocculated clay that just needs washing."
      )
    end

    def slaking_and_sieving_check(mesh:)
      Check.new(
        id: "slaking_sieving",
        title: "Bone-Dry Slaking, Levigation & Wet Sieving (#{mesh})",
        difficulty: "30 min + drying · Studio",
        tools: "2 buckets, water, #{mesh} sieve, plaster bat or clean pillowcase",
        steps: [
          "Dry lumps completely until bone-dry, then submerge in water without stirring first and watch how fast they crumble (slake).",
          "Mix to a thin watery slip; optionally levigate by pausing 30–60 seconds so heavy sand/gravel drops out, then pour the suspended clay water through #{mesh} (never dry-sieve or dry-sand wild clay).",
          "Let settle overnight, siphon off clear top water, and dewater the smooth slip on a plaster bat or hanging pillowcase until wedgeable."
        ],
        what_it_tells_you: "Removes roots, gravel, and coarse shell fragments, separates sandy silt via levigation, and reveals whether the clay is slakeable or hard indurated shale.",
        stop_flag: "If rocks/grit exceed ~50% or lumps refuse to slake after 24 hours, you are dealing with shale/rock rather than plastic clay."
      )
    end

    def coil_plasticity_check
      Check.new(
        id: "coil_plasticity",
        title: "Finger Coil & Loop Bend Plasticity Check",
        difficulty: "5 min · Studio",
        tools: "Wedgeable clay pat",
        steps: [
          "Roll a pencil-thick coil (~10 mm diameter, 15 cm long) on a damp plaster or canvas surface.",
          "Wrap the coil around two fingers (or bend into a tight U-loop) and check the outside curve."
        ],
        what_it_tells_you: "Smooth bend without cracks = plastic clay; surface tears = short/silty (needs plastic clay addition); sticky grease-like feel = possible high-shrinkage smectite/bentonite.",
        stop_flag: "Extremely sticky, swelling clay that cracks badly as it dries may contain expansive smectite/bentonite (use only in small additions)."
      )
    end

    def vinegar_carbonate_check
      Check.new(
        id: "vinegar_fizz",
        title: "Vinegar Carbonate Fizz Check (Calcite Screen)",
        difficulty: "2 min · Kitchen",
        tools: "Plain 5% white household vinegar, dropper, knife",
        steps: [
          "Scratch or crush a pea-sized dry crumb and apply 3–5 drops of plain 5% white vinegar.",
          "Watch closely (and listen near your ear) for immediate fizzing or foaming bubbles."
        ],
        what_it_tells_you: "Fizzing detects calcium carbonate (calcite/shell/limestone grit). IMPORTANT: Cold 5% vinegar does NOT reliably fizz on dolomite (CaMg(CO₃)₂) or detect gypsum (CaSO₄·2H₂O), both of which can still cause firing defects.",
        stop_flag: "Strong fizz means high calcite content — fine sieve thoroughly or discard for bodies; even pea-sized limestone grains cause destructive lime-popping."
      )
    end

    def drying_shrinkage_bar_check
      Check.new(
        id: "drying_bar",
        title: "10 cm Drying Shrinkage & Warping Bar",
        difficulty: "2–3 days air dry · Studio",
        tools: "Ruler, needle tool, flat board",
        steps: [
          "Make two flat clay test bars (~12 × 3 × 1 cm), score an exact 100 mm (10.0 cm) wet gauge line on each, and flip daily while drying slowly under loose plastic.",
          "Measure the bone-dry mark length: Drying Shrinkage % = (L_wet − L_dry) / L_wet × 100 (or 100 − dry mm on a 100 mm line).",
          "Check for edge cracks, curling, or efflorescence (fuzzy white soluble-salt crust)."
        ],
        what_it_tells_you: "Drying shrinkage above ~7.5–8% warns of high cracking/warping risk unless tempered with sand/grog or blended with a leaner clay.",
        stop_flag: "Severe curling or cracking during gentle drying means the clay cannot be used 100% solo without tempering or blending.",
        calculator: :drying_shrinkage
      )
    end

    def catcher_bowl_fire_and_absorption_check
      Check.new(
        id: "catcher_fire_absorption",
        title: "Bisque Catcher-Bowl Test Fire & ASTM C373 Boiling Absorption",
        difficulty: "1 kiln cycle + boil · Studio",
        tools: "Thick bisque catcher bowl coated with alumina kiln wash, pot for boiling, 0.1 g scale",
        steps: [
          "Place a stamped 100 mm dry shrinkage bar INSIDE a deep, thick bisque bowl coated with alumina hydrate / EPK kiln wash (never directly on a bare kiln shelf).",
          "Start at a conservative cone (e.g., Cone 06–04 first, then higher cones only inside a deeper catch cup) with slow oxidation venting.",
          "Compute total linear shrinkage from the original wet mark: Total Shrinkage % = (L_wet − L_fired) / L_wet × 100 (note: drying % and firing % are on different baselines and do not add linearly).",
          "Measure open porosity properly (per ASTM C373): weigh bone-dry (W_dry), submerge and boil 2 hours, turn off heat and leave submerged 24 hours to cool, pat surface damp-dry, weigh (W_sat), and compute Absorption % = (W_sat − W_dry) / W_dry × 100. Do NOT substitute a 24-hour cold soak alone — cold soaking systematically under-measures true absorption.",
          "Re-inspect fired bars after boiling and again after several days in humid air to catch delayed lime-popping (CaO + H₂O → Ca(OH)₂ expansion often appears days to weeks post-firing)."
        ],
        what_it_tells_you: "Reveals safe maturing window, bloating/overfiring point, vitrification tightness (<0.5–1% tight functional stoneware; <2% upper stoneware limit; 5–15% earthenware), and delayed lime-popping.",
        stop_flag: "STOP firing higher if the bar bloats, foams, or slumps/melts — wild low-fire clays can liquefy abruptly by Cone 6.",
        calculator: :shab
      )
    end

    def slip_or_melt_test_check
      Check.new(
        id: "slip_melt_test",
        title: "Deep Bisque Catcher-Cup Melt & Slip Adhesion Test",
        difficulty: "1 kiln cycle · Studio",
        tools: "2 bisque test tiles (vertical + flat) inside a kiln-washed catcher dish",
        steps: [
          "Wet-sieve a small test batch to 80–100 mesh and apply thick + thin coats to a bisque tile seated inside a deep kiln-washed catch bowl.",
          "If testing for slip/engobe, also apply onto leather-hard clay and check for flaking or shivering after firing.",
          "Fire at your target cone first inside the catch bowl before ever glazing ware."
        ],
        what_it_tells_you: "Shows whether the material melts, crawls, crazes, shivers, or stays refractory — without risking kiln shelves.",
        stop_flag: "If the fired test runs, bubbles violently, or smells acrid, do not use without lab chemistry and proper ventilation."
      )
    end

    def fibrous_asbestiform_check
      Check.new(
        id: "fibrous_asbestos",
        title: "STOP-First Visual & 10× Loupe Fibrous Mineral Check",
        difficulty: "2 min · Before touching with a hammer",
        tools: "10× jeweler's loupe, bright light (no hammer yet)",
        steps: [
          "Inspect the intact rock surface before breaking or crushing anything.",
          "Look for silky, hair-like, cottony, or splintery needle bundles (often white, grey-green, or pale blue-green), or greasy/waxy green serpentinite veins.",
          "Check crystal cleavage if broken naturally: blocky ~90° steps (feldspar) vs. thin 56°/124° diamond splinters (amphibole)."
        ],
        what_it_tells_you: "Screens out potential asbestiform amphiboles (tremolite/actinolite), chrysotile serpentine, and fibrous erionite before dust is generated.",
        stop_flag: "STOP and discard outdoors if the specimen shows fibrous, silky, cottony, or needle-splinter bundles — NEVER crush or dry-saw."
      )
    end

    def archimedes_sg_check
      Check.new(
        id: "archimedes_sg",
        title: "Archimedes Specific Gravity (Water Displacement Density Check)",
        difficulty: "3 min · Studio Scale",
        tools: "0.01 g or 0.1 g digital scale, cup of water, thin thread",
        steps: [
          "Use this ONLY on a dense, non-porous, relatively uniform rock or single mineral cobble (vesicular pumice, porous sandstone, or mixed rocks skew bulk density).",
          "Weigh the clean, dry specimen (W_dry).",
          "Set a cup of water on the scale and TARE to 0.00 g. Suspend the specimen completely underwater by a thin thread without touching the sides or bottom, and record the displaced-water reading (W_displaced).",
          "Calculate SG = W_dry / W_displaced (equivalent to the hanging-balance formula W_dry / (W_dry − W_submerged))."
        ],
        what_it_tells_you: "Pure quartz/feldspar sit around SG 2.55–2.75; dense mafic basalt/diabase ~2.85–3.05; heavy barium/lead spars jump above SG 4.0. IMPORTANT: Polymineralic rocks give only a bulk average — 10–15% barite or galena inside quartz gangue can still read SG ~2.9–3.1.",
        stop_flag: "STOP if a dense specimen reads SG ≥ 4.0 (classic warning for toxic barium barite/witherite, cerussite/anglesite, or galena).",
        calculator: :archimedes_sg
      )
    end

    def mohs_hardness_check
      Check.new(
        id: "mohs_hardness",
        title: "Mohs Scratch Hardness Test (Single Mineral Grains)",
        difficulty: "2 min · Field / Studio",
        tools: "Fingernail (~2.5), pre-1982 copper coin/wire (~3.0–3.5), iron nail (~4.5–5.0), window glass (~5.5), steel knife blade (~5.5–6.5), quartz (~7)",
        steps: [
          "Test individual fresh, unweathered mineral crystals — NOT friable composite rocks (poorly cemented quartz sandstone crumbles under a fingernail even though quartz grains are H 7).",
          "Try scratching the fresh mineral face with your fingernail, copper, iron nail, and a steel pocketknife (note: hardened steel blades reach H 6–6.5 and can scratch feldspar H 6).",
          "Then see if a sharp corner of the mineral scratches soda-lime window glass (~5.5) or quartz (7)."
        ],
        what_it_tells_you: "Separates soft carbonates/talc/gypsum (H 1–3.5) from feldspars (~6) and quartz (~7).",
        stop_flag: "Very soft (H ≤ 3) bright orange, scarlet, or heavy metallic crystals are red flags for toxic Pb/Hg/As/Sb minerals."
      )
    end

    def v_streak_tools
      "Unglazed VITRIFIED white porcelain streak plate (fired Cone 6–10, Mohs ~6.5–7.0 — NOT low-fire Cone 06 bisque)"
    end

    def vitrified_streak_check
      Check.new(
        id: "bisque_streak",
        title: "Vitrified Porcelain Streak Plate Test",
        difficulty: "2 min · Studio",
        tools: v_streak_tools,
        steps: [
          "Verify your tile is fully vitrified unglazed porcelain (Cone 6–10 fired): soft low-fire Cone 06 bisque (~H 3–4) simply gouges into white tile dust and gives false white streaks.",
          "Draw a fresh mineral corner firmly across the vitrified porcelain plate and inspect the powder streak color in good light (note: minerals harder than ~6.5 such as quartz, garnet, or hard pyrite may scratch the plate instead of leaving powder)."
        ],
        what_it_tells_you: "White/colorless = silicate or carbonate; cherry-red = anhydrous hematite; yellow-ochre = goethite/limonite; greenish-black = likely sulfide (pyrite/chalcopyrite).",
        stop_flag: "STOP if you get a greenish-black metallic streak (sulfides), sooty black staining streak (manganese pyrolusite), or bright scarlet/orange streak on a soft mineral."
      )
    end

    def rock_acid_fizz_check
      Check.new(
        id: "rock_acid_fizz",
        title: "Vinegar (and Optional 10% HCl) Carbonate & Sulfide Check",
        difficulty: "3 min · Outdoors w/ eye protection",
        tools: "5% white vinegar (or diluted 10% muriatic HCl outdoors with gloves/goggles)",
        steps: [
          "Test a freshly scratched powder spot with household vinegar first; calcite/limestone fizzes briskly.",
          "If using 10% HCl outdoors on powdered rock: slow powder-only fizz points toward dolomite; rotten-egg H₂S smell indicates acid-volatile sulfides (pyrrhotite, galena, sphalerite).",
          "Keep in mind that pyrite (FeS₂) and chalcopyrite (CuFeS₂) do NOT release H₂S odor in cold dilute HCl — lack of odor does not rule out pyrite."
        ],
        what_it_tells_you: "Distinguishes carbonate flux rocks (limestone/marble/dolomite) from non-carbonate silicates and flags acid-volatile sulfides.",
        stop_flag: "STOP if acid produces a rotten-egg (H₂S) odor — indicates reactive sulfide minerals that off-gas toxic SO₂ in a kiln."
      )
    end

    def magnet_sweep_check
      Check.new(
        id: "magnet_sweep",
        title: "Neodymium Magnet Check (Iron & Tramp Steel Screen)",
        difficulty: "1 min · Studio",
        tools: "Strong magnet inside a thin plastic baggie",
        steps: [
          "Touch a bagged magnet to the rock or stir it through wet clay/ash slurry.",
          "Pull the baggie inside-out to inspect any black magnetic grains (magnetite or crusher tramp steel)."
        ],
        what_it_tells_you: "Detects magnetic iron oxides (magnetite) or iron filings from rock crushers/tools that cause unexpected dark speckling.",
        stop_flag: nil
      )
    end

    def wet_crush_and_catcher_cup_melt_check
      Check.new(
        id: "wet_crush_melt",
        title: "Thermal-Shock, Wet Ball-Milling & Deep Catcher-Cup Melt Test",
        difficulty: "1–2 kiln cycles · Studio",
        tools: "Bisque catcher bowl, cold water bucket, heavy canvas bag + hammer outdoors, wet ball mill (ceramic media), P100 mask",
        steps: [
          "Only after passing earlier safety checks: thermal-shock hard igneous rocks (granite, quartz, feldspar) by calcining them in a bisque/fire (~600–800 °C inside a sacrificial dish) and plunging carefully into cold water to fracture crystals.",
          "Break damp rock wrapped in heavy canvas/plastic outdoors wearing safety glasses and a P100 respirator, then wet-grind in a ball mill (ceramic/alumina media, milkshake consistency, 24–48 hr) or wet mortar to 120–200 mesh — never dry-mill silicate rock (and avoid over-milling into hard-panning paste).",
          "Paint thick and thin coats onto a vertical + flat bisque tile inside a deep alumina-washed catcher bowl, and test fire (try a 50/50 or line blend with whiting/ash if the solo rock stays refractory)."
        ],
        what_it_tells_you: "Shows actual high-temperature melting behavior (refractory, stiff matte, fluid melt, or foaming) safely without hand-mortar frustration.",
        stop_flag: "Never dry-crush or dry-grind quartz-bearing rock without industrial dust extraction — acute silicosis hazard."
      )
    end

    def grog_blend_bar_check
      Check.new(
        id: "grog_blend_bar",
        title: "Blended 15% Test Bar (Shrinkage & Dunting Check)",
        difficulty: "1 kiln cycle · Studio",
        tools: "Known commercial clay body, wet-screened grit/grog, bisque catcher tile",
        steps: [
          "Screen the crushed rock/sand cleanly (e.g., 20–60 mesh for grog) and wedge 15% into a small bar of known studio clay.",
          "Dry slowly and fire inside a catcher bowl to see if grains pop, melt, bleed iron, or crack the clay body (quartz inversion dunting)."
        ],
        what_it_tells_you: "Tests physical compatibility, lime-popping, and thermal cracking inside a real clay body.",
        stop_flag: "If white/grey pockets pop open after firing (lime-popping) or bars crack cleanly around grains, reject or wash/remove carbonates."
      )
    end

    def ash_dry_screen_and_magnet_check
      Check.new(
        id: "ash_screen_magnet",
        title: "Dry Ash Screen & Magnet Sweep (Outdoor / P100 + Goggles)",
        difficulty: "10 min · Outdoors",
        tools: "P100 respirator, tight-fitting goggles, 20–40 mesh screen, bagged magnet",
        steps: [
          "Work outdoors wearing a P100 mask and goggles (ash dust is strongly alkaline); screen out unburned charcoal, nails, staples, and bone.",
          "Sweep with a bagged magnet to pull hidden hardware/tacks from pallet or scrap wood."
        ],
        what_it_tells_you: "Removes physical trash and metal; confirms you only burn clean untreated natural wood (never pressure-treated, painted, or CCA lumber!).",
        stop_flag: "STOP immediately if ash came from painted, stained, or pressure-treated wood (contains copper, chromium, arsenic, or lead)."
      )
    end

    def ash_alkali_wash_check
      Check.new(
        id: "ash_wash",
        title: "Caustic pH Check & Water-Washing Test",
        difficulty: "2–3 days · Gloves & Goggles",
        tools: "Alkali-resistant gloves, eye protection, bucket, pH strips (optional)",
        steps: [
          "Wear gloves and goggles: add water to ash outdoors and stir carefully (unwashed ash makes caustic potassium hydroxide lye, pH 11–13).",
          "Let settle, decant the brown alkaline water safely, and repeat 3–5 rinses if you want washed ash (safer on hands, stable bucket rheology, less runny), then wet-sieve 80–100 mesh."
        ],
        what_it_tells_you: "Separates soluble caustic fluxes from insoluble calcium/silica/phosphorus ash fraction.",
        stop_flag: "Do not touch wet unwashed ash slurry with bare skin — chemical burns occur slowly before you feel pain."
      )
    end

    def ash_washed_vs_unwashed_blend_check
      Check.new(
        id: "ash_clay_starter_blend",
        title: "50/50 Wood-Ash + Local Clay Starter Test & Binder Check",
        difficulty: "1 kiln cycle · Studio",
        tools: "Washed (or cautiously gloved unwashed) ash, 80-mesh wild clay, 0.2% CMC gum or 1–2% bentonite, deep catch bowl",
        steps: [
          "Compare washed vs. unwashed ash purposefully: unwashed ash retains soluble potash/soda (melts lower and runs more, but gels/hard-pans in the bucket), while washed ash melts slightly hotter and stays stable.",
          "Mix a 50/50 dry-weight starter test of ash + wild clay (or run a 6-step Line Blend in Studio Tools); add 0.2% CMC gum or 1–2% bentonite if the glaze cracks or hard-pans.",
          "Fire vertical test tiles inside deep alumina-washed catch cookies, starting with conservative thickness."
        ],
        what_it_tells_you: "Reveals whether your ash + local clay forms a balanced Cone 6–10 natural glaze or needs more clay (stiffener) or feldspar/ash (flux).",
        stop_flag: "High-ash corners can turn water-thin at peak cone and flow over tile bottoms — never fire without a deep catch cookie."
      )
    end

    def terra_sigillata_check
      Check.new(
        id: "terra_sigillata",
        title: "Deflocculated Terra Sigillata Fine-Fraction Separation (Optional)",
        difficulty: "24 hr settle · Studio",
        tools: "Tall clear jar, 0.2–0.5% soda ash or Darvan 7, siphon tube, soft brush",
        steps: [
          "Mix 80–100 mesh wild clay slip to ~1.15 specific gravity (thin milk consistency) with ~0.3–0.5% soda ash or Darvan 7 deflocculant.",
          "Let settle undisturbed for 18–24 hours so coarse silica and mica drop to the bottom.",
          "Siphon off the ultra-fine suspended middle/upper layer, apply thin coats to bone-dry ware, buff gently with soft cloth, and test fire (Cone 08–04 for sheen; higher cones vitrify matte/satin)."
        ],
        what_it_tells_you: "Isolates sub-micron clay platelets for burnished satin-sheen slips without commercial glaze.",
        stop_flag: nil
      )
    end
  end
end
