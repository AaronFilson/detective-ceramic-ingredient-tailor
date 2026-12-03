# frozen_string_literal: true

module Guidance
  # Translates geological lithology terms and USDA soil mineralogy classes into
  # plain-English ceramic scouting hints without ever guessing sample chemistry.
  class GeologyGlossary
    ENTRIES = [
      [ /\bsmectit\w*|\bmontmorillonit\w*/i, "Swelling clay group — very plastic, high drying shrinkage and cracking risk unless tempered." ],
      [ /\bkaolinit\w*|\bkaolin\b/i, "Refractory, lower-shrinkage clay mineral group — fires lighter and withstands higher cones." ],
      [ /\billit\w*/i, "Potash-bearing mica-clay group — common in shales/brick clays; tends to mature earlier (low- to mid-fire)." ],
      [ /\bhalloysit\w*/i, "Tubular kaolin-group clay — often low iron; watch for drying sensitivity." ],
      [ /\bmixed\b/i, "Mixed clay mineralogy — physical shrinkage, plasticity, and cone tests are essential." ],
      [ /\bmicaceous\b|\bmica\b|\bmuscovite\b|\bbiotite\b/i, "Platy mica flakes — adds sheen/speckle; biotite supplies iron and flux." ],
      [ /\bcalcareous\b|\bcalcite\b|\blimestone\b|\bchalk\b|\bmarl\b/i, "Calcium-carbonate rich — lime-popping hazard in clay bodies; calcium flux in Cone 6–10 glazes." ],
      [ /\bdolomit\w*|\bmarble\b/i, "Calcium-magnesium carbonate — slow to fizz in cold vinegar; matte/magnesia flux in glazes." ],
      [ /\bshale\b|\bmudstone\b|\bsiltstone\b|\bargillit\w*/i, "Compressed ancient mud/silt — often makes fusible earthenware/stoneware or slip glaze after slaking or wet-grinding." ],
      [ /\balluvi\w*|\bfluvial\b|\bfloodplain\b/i, "River-deposited sediment — sorted clay/silt/sand layers; test depth horizons individually." ],
      [ /\bglacial\b|\btill\b|\bdrift\b|\bglaciolacustrine\b|\blacustrine\b/i, "Glacial or lake-bed sediment — lake beds often hold smooth plastic clay; tills mix rock flour, gravel, and lime." ],
      [ /\bloess\b/i, "Wind-blown silt — low natural plasticity; often melts as an iron-bearing slip glaze at high fire." ],
      [ /\bbasalt\w*|\bdiabas\w*|\bdolerit\w*|\bgabbro\b|\bandesit\w*|\bamphibolit\w*/i, "Iron/calcium/magnesia-rich dark igneous rock — frequently melts solo or with small flux additions at Cone 6–10." ],
      [ /\bgranit\w*|\bgranodiorit\w*|\bdacit\w*|\brhyolit\w*/i, "Silica- and feldspar-rich igneous rock — common wild glaze base once fine-ground (often needs added calcium/ash flux at Cone 6)." ],
      [ /\bpegmatit\w*|\bfeldspar\b|\bsyenit\w*|\bnephelin\w*|\banorthosit\w*/i, "Coarse alkali/alumina-silicate rock — classic natural feldspar-style flux source for glazes." ],
      [ /\bpumic\w*|\btephra\b|\bvolcanic\s+ash\b|\btuff\b|\bobsidian\b/i, "Glassy volcanic ash/glass — naturally fine or friable; often melts cleanly in Cone 6–10 glazes." ],
      [ /\bquartzit\w*|\bquartz\b|\bsandstone\b|\bchert\b|\bflint\b/i, "High-silica rock/sand — refractory glass-former and grog; never dry-grind (silicosis hazard)." ],
      [ /\bgneiss\b|\bschist\b|\bslate\b|\bphyllit\w*/i, "Metamorphic rock — mixed quartz/feldspar/mica; slates can melt as slips, schists often hold high mica." ],
      [ /\bserpentin\w*|\bperidotit\w*|\bultramafic\b/i, "Magnesium-rich ultramafic rock — STOP-check with 10× loupe for fibrous asbestos/tremolite before collecting or crushing." ]
    ].freeze

    def self.hint_for(term)
      text = term.to_s.strip
      return nil if text.empty?

      match = ENTRIES.find { |pattern, _hint| text.match?(pattern) }
      match&.last
    end

    def self.hints_for_terms(terms, limit: 4)
      seen_hints = {}
      Array(terms).filter_map do |term|
        hint = hint_for(term)
        next if hint.nil? || seen_hints[hint]

        seen_hints[hint] = true
        { term: term.to_s, hint: hint }
      end.first(limit)
    end
  end
end
