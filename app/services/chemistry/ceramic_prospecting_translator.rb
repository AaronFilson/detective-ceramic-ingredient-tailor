# frozen_string_literal: true

module Chemistry
  # Translates USGS MRDS and Mindat.org mineral locality records from collector /
  # mining terminology into ceramic raw-material prospecting guidance ("Gangue vs. Gem"):
  # what homogeneous host/dump-pile matrix a potter harvests for Seger UMF oxides,
  # which accessory pocket crystals must be culled as studio hazards, and which
  # hand-specimen determinative test to run at the outcrop.
  class CeramicProspectingTranslator
    RULES = [
      {
        archetype: "Zoned Pegmatite / Feldspar Prospect",
        pattern: /\b(pegmatite|spodumene|petalite|lepidolite|feldspar|microcline|albite|cleavelandite|orthoclase|beryl|tourmaline|muscovite)\b/i,
        harvest: "Harvest uniform dump-pile microcline (K₂O), cleavelandite albite (Na₂O), graphic granite (~72% spar / 28% quartz), or woody spodumene/petalite laths (Li₂O).",
        cull: "Cull hexagonal beryl (BeO berylliosis), purple lepidolite/fluorite/topaz (HF kiln gas), and dark radioactive U/Th oxides.",
        field_tip: "10× loupe separates striated Na-plagioclase from perthitic K-spar; SG 3.18 + SW UV separates spodumene from 2.56 feldspar."
      },
      {
        archetype: "Calc-Silicate Skarn / Wollastonite–Talc Zone",
        pattern: /\b(skarn|wollastonite|diopside|tremolite|talc|soapstone|steatite|garnet|vesuvianite|scheelite)\b/i,
        harvest: "Harvest massive white bladed wollastonite (CaSiO₃), pale green diopside (CaMgSi₂O₆), or pure steatite talc for zero/low-LOI CaO·MgO fluxes.",
        cull: "Strictly cull fibrous/splintery tremolite–actinolite amphibole (56°/124° diamond cleavage — regulated asbestos hazard).",
        field_tip: "Check SW UV (wollastonite glows yellow-orange; scheelite glows ice-blue) and verify blocky ~90° cleavage vs. 56°/124° amphibole needles."
      },
      {
        archetype: "Hydrothermal Kaolin / China-Stone Alteration Halo",
        pattern: /\b(kaolin|kaolinite|halloysite|pyrophyllite|argillic|alunite|china\s*stone|cornwall)\b/i,
        harvest: "Harvest bleached white argillic wallrock (primary low-Fe/Ti kaolin or halloysite) and partially kaolinized granite ('Cornish Stone' / petuntse).",
        cull: "Cull unweathered grey/brass pyrite veinlets below the oxidation zone and heavy white barite veins (SG 4.48).",
        field_tip: "Slake a lump in water and fire a raw white biscuit to Cone 10 to verify <1% Fe₂O₃ + TiO₂ translucency."
      },
      {
        archetype: "Volcanic Tephra / Pumice / Bentonite Bed",
        pattern: /\b(pumice|perlite|obsidian|tephra|ash|rhyolite|vitrophyre|bentonite|montmorillonite|zeolite)\b/i,
        harvest: "Harvest unconsolidated vitric volcanic ash/pumice/perlite as a natural amorphous frit (ΔH_fus = 0), or diagenetic bentonite as a 2% glaze suspender.",
        cull: "Avoid erionite-bearing altered saline tuffs; wear P100 respiratory protection when sieving fine vitric shards.",
        field_tip: "Low SG (2.35–2.45) and conchoidal glassy luster confirm amorphous volcanic glass that melts 100–150 °C earlier than granite."
      },
      {
        archetype: "Mafic Traprock / Basalt–Andesite Quarry",
        pattern: /\b(basalt|traprock|diabase|gabbro|andesite|olivine|dunite)\b/i,
        harvest: "Request -200 mesh cyclone baghouse crusher fines or #10 screenings — flood basalt melts solo at Cone 8–10 into glossy tenmoku/kaki.",
        cull: "Sweep wet slurry with a bagged N52 neodymium magnet to strip jaw-crusher tramp steel before glazing.",
        field_tip: "SG ~2.95–3.05 confirms iron-rich mafic basalt (~11–14% Fe₂O₃(T)) vs. lighter grey dacite (~2.6)."
      },
      {
        archetype: "Carbonate Limestone / Dolostone Prospect",
        pattern: /\b(limestone|marble|calcite|dolomite|dolostone|magnesite|travertine|chalk)\b/i,
        harvest: "Harvest clean crystalline marble/limestone (whiting, CaCO₃) or dolostone (CaMg(CO₃)₂) for Cone 6–10 RO glaze fluxes.",
        cull: "Reject abnormally heavy white spar (SG > 4.0 = toxic witherite BaCO₃ or barite BaSO₄) and chert nodules (H 7).",
        field_tip: "Calcite fizzes briskly in cold vinegar; dolomite (SG 2.85) only fizzes when knife-powdered under 10% HCl."
      },
      {
        archetype: "Heavy-Mineral Placer / Ti–Zr–Fe Black Sand",
        pattern: /\b(placer|rutile|ilmenite|zircon|magnetite|chromite|cassiterite|monazite|black\s*sand)\b/i,
        harvest: "Pan magnetite, ilmenite, and rutile concentrates for speckled stoneware/floating-blue TiO₂, or downstream slackwater clay lenses.",
        cull: "Cull honey-yellow monazite/xenotime heavy sands (Th/U NORM alpha-gamma hazard) and chromite if firing near tin-white glazes.",
        field_tip: "Use N52 magnet to separate magnetite (Fe₃O₄) from weakly magnetic ilmenite (FeTiO₃) and non-magnetic straw-streak rutile (TiO₂)."
      },
      {
        archetype: "Oxidized Gossan / Metallic Vein Occurrence",
        pattern: /\b(hematite|goethite|limonite|ochre|manganese|pyrolusite|copper|malachite|cobalt|pyrite|chalcopyrite|galena|sphalerite)\b/i,
        harvest: "Collect only small pigment quantities (1–5% additions) of oxidized upper-gossan red hematite or yellow goethite ochre.",
        cull: "Strictly avoid primary sulfides (galena PbS, arsenopyrite FeAsS, pyrite FeS₂), barite/witherite gangue, and excess pyrolusite (MnO₂ fumes/blisters).",
        field_tip: "Porcelain bisque streak separates cherry-red hematite and yellow goethite from greenish-black sulfides and scarlet toxic Hg/As minerals."
      }
    ].freeze

    def self.call(occurrence)
      new(occurrence).call
    end

    def initialize(occurrence)
      @occurrence = occurrence
    end

    def call
      haystack = build_haystack
      matched = RULES.find { |rule| haystack.match?(rule[:pattern]) }

      if matched
        {
          archetype: matched[:archetype],
          harvest_summary: matched[:harvest],
          cull_summary: matched[:cull],
          field_test_tip: matched[:field_tip]
        }
      else
        {
          archetype: "Hard-Rock Mineral Occurrence",
          harvest_summary: "Inspect uniform host silicate/carbonate gangue on tailings rather than trace metallic ore veins.",
          cull_summary: "Screen out heavy spars (SG > 4.0), sulfides, fluorite, and fibrous amphiboles before crushing.",
          field_test_tip: "Run Mohs scratch, bisque-tile streak, 10% HCl powder fizz, and Archimedes SG on a representative cobble."
        }
      end
    end

    private

    def build_haystack
      return "" if @occurrence.nil?

      parts = []
      parts << @occurrence.name if @occurrence.respond_to?(:name)
      parts << @occurrence.deposit_type if @occurrence.respond_to?(:deposit_type)
      parts.concat(Array(@occurrence.commodities)) if @occurrence.respond_to?(:commodities)
      parts.concat(Array(@occurrence.minerals)) if @occurrence.respond_to?(:minerals)
      if @occurrence.respond_to?(:raw_metadata) && @occurrence.raw_metadata.is_a?(Hash)
        parts << @occurrence.raw_metadata["ceramic_role"]
      end
      parts.compact.join(" ")
    end
  end
end
