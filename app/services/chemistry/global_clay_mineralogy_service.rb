# frozen_string_literal: true

module Chemistry
  # Estimates quantitative subsoil clay-mineralogy distributions (% Quartz/Silt,
  # % Kaolinite/Halloysite, % Illite/Mica, % Smectite, % Chlorite/Vermiculite,
  # % Fe/Al Oxides) worldwide when empirical QXRD reference points are unavailable.
  #
  # Grounded in:
  # 1. Ito & Wagai (2017), "Global distribution of clay-size minerals on land surface
  #    for biogeochemical and climatological studies", Scientific Data 4:170103 (CC-BY 4.0).
  # 2. Grim (1968) / USDA Soil Taxonomy CEC-to-clay mineral activity calibration.
  # 3. Viscarra Rossel (2011) / CSIRO Soil & Landscape Grid of Australia (SLGA)
  #    spectroscopic clay-mineralogy layers when cached/available for Australian pins.
  class GlobalClayMineralogyService
    Result = Struct.new(
      :fractions,
      :dominant_clay_family,
      :source_label,
      :citation,
      :studio_note,
      keyword_init: true
    )

    # Ito & Wagai (2017, Table 2) subsoil clay-fraction phyllosilicate + oxide priors
    # by Soil Taxonomy / WRB order (normalized to 100% clay-fraction mineral suite).
    ORDER_CLAY_PRIORS = {
      oxisol:     { kaolinite: 68.0, illite: 8.0,  smectite: 3.0,  chlorite: 3.0,  fe_al_oxides: 18.0 },
      ultisol:    { kaolinite: 56.0, illite: 20.0, smectite: 8.0,  chlorite: 6.0,  fe_al_oxides: 10.0 },
      vertisol:   { kaolinite: 14.0, illite: 18.0, smectite: 58.0, chlorite: 5.0,  fe_al_oxides: 5.0  },
      aridisol:   { kaolinite: 16.0, illite: 36.0, smectite: 34.0, chlorite: 9.0,  fe_al_oxides: 5.0  },
      mollisol:   { kaolinite: 15.0, illite: 38.0, smectite: 35.0, chlorite: 8.0,  fe_al_oxides: 4.0  },
      alfisol:    { kaolinite: 28.0, illite: 36.0, smectite: 24.0, chlorite: 7.0,  fe_al_oxides: 5.0  },
      spodosol:   { kaolinite: 20.0, illite: 38.0, smectite: 12.0, chlorite: 22.0, fe_al_oxides: 8.0  },
      andisol:    { kaolinite: 46.0, illite: 12.0, smectite: 12.0, chlorite: 6.0,  fe_al_oxides: 24.0 },
      glaciated:  { kaolinite: 10.0, illite: 48.0, smectite: 12.0, chlorite: 25.0, fe_al_oxides: 5.0  },
      deltaic_nl: { kaolinite: 12.0, illite: 46.0, smectite: 30.0, chlorite: 8.0,  fe_al_oxides: 4.0  },
      australian: { kaolinite: 58.0, illite: 24.0, smectite: 12.0, chlorite: 2.0,  fe_al_oxides: 4.0  },
      inceptisol: { kaolinite: 26.0, illite: 38.0, smectite: 20.0, chlorite: 11.0, fe_al_oxides: 5.0  }
    }.freeze

    def self.call(soil_profile:, lat: nil, lng: nil, geologic_unit: nil, csiro_override: nil)
      new(
        soil_profile: soil_profile,
        lat: lat,
        lng: lng,
        geologic_unit: geologic_unit,
        csiro_override: csiro_override
      ).call
    end

    def initialize(soil_profile:, lat: nil, lng: nil, geologic_unit: nil, csiro_override: nil)
      @soil = soil_profile
      @lat = (lat || soil_profile&.latitude)&.to_f
      @lng = (lng || soil_profile&.longitude)&.to_f
      @unit = geologic_unit
      @csiro_override = csiro_override
      @regime = nil
    end

    def call
      return nil if @soil.nil?

      best_hz = @soil.clay_rich_horizon
      clay_mass_pct = (best_hz&.dig("clay_pct") || @soil.max_clay_pct || 28.0).to_f.clamp(8.0, 85.0)
      non_clay_pct = (100.0 - clay_mass_pct).clamp(15.0, 92.0)

      csiro = @csiro_override
      if csiro.nil? && @lat && @lng && defined?(Clients::CsiroSlgaClient)
        csiro = Clients::CsiroSlgaClient.cached_lookup(lat: @lat, lng: @lng)
      end

      if csiro.present?
        clay_suite, source_label, citation = build_csiro_suite(csiro)
      else
        clay_suite, source_label, citation = build_ito_wagai_suite(best_hz)
        calibrate_with_cec_and_ph!(clay_suite, best_hz)
      end

      # Partition bulk whole-soil mass into clay-fraction phyllosilicates/oxides + non-clay quartz/feldspar/calcite
      max_calcite = [ non_clay_pct - 5.0, 0.0 ].max
      caco3_pct = (best_hz&.dig("caco3_pct") || @soil.max_caco3_pct || 0.0).to_f.clamp(0.0, [ 35.0, max_calcite ].min)
      silicate_silt_sand = [ non_clay_pct - caco3_pct, 5.0 ].max
      feldspar_share = glaciated_or_granitic? ? 0.24 : 0.14
      quartz_pct = (silicate_silt_sand * (1.0 - feldspar_share)).round(1)
      feldspar_pct = (silicate_silt_sand * feldspar_share).round(1)

      scale = clay_mass_pct / 100.0
      fractions = {
        "quartz" => quartz_pct,
        "kaolinite" => (clay_suite[:kaolinite] * scale).round(1),
        "illite" => (clay_suite[:illite] * scale).round(1),
        "smectite" => (clay_suite[:smectite] * scale).round(1),
        "chlorite" => (clay_suite[:chlorite] * scale).round(1),
        "fe_al_oxides" => (clay_suite[:fe_al_oxides] * scale).round(1),
        "feldspar" => feldspar_pct,
        "calcite" => caco3_pct.round(1)
      }
      residual = (100.0 - fractions.values.sum).round(1)
      if residual != 0.0 && (fractions["quartz"] + residual) >= 0.0
        fractions["quartz"] = (fractions["quartz"] + residual).round(1)
      end

      dominant = classify_dominant_family(clay_suite)
      Result.new(
        fractions: fractions,
        dominant_clay_family: dominant,
        source_label: source_label,
        citation: citation,
        studio_note: build_studio_note(dominant, fractions)
      )
    end

    private

    def build_csiro_suite(csiro)
      k = csiro["kaolinite"].to_f
      i = csiro["illite"].to_f
      s = csiro["smectite"].to_f
      sum = k + i + s
      sum = 100.0 if sum <= 0.0
      norm = 95.0 / sum
      [
        {
          kaolinite: k * norm,
          illite: i * norm,
          smectite: s * norm,
          chlorite: 2.0,
          fe_al_oxides: 3.0
        },
        "CSIRO SLGA 90m Spectroscopic Clay Grid",
        csiro["citation"] || "Viscarra Rossel (2011) / CSIRO SLGA (CC-BY 4.0)"
      ]
    end

    def build_ito_wagai_suite(best_hz)
      @regime = infer_soil_order_regime(best_hz)
      base = ORDER_CLAY_PRIORS.fetch(@regime).dup
      label = case @regime
      when :australian then "Ito & Wagai (2017) + Australian Regolith Prior"
      when :glaciated  then "Ito & Wagai (2017) · Glaciated Shield Prior"
      when :deltaic_nl then "Ito & Wagai (2017) · Rhine-Meuse Marine/Fluvial Prior"
      when :andisol    then "Ito & Wagai (2017) · Volcanic Andisol Prior"
      else "Ito & Wagai (2017) Soil Clay-Mineralogy Prior"
      end
      [
        base,
        label,
        "Ito & Wagai (2017), Scientific Data 4:170103 (CC-BY 4.0) + Grim (1968) CEC/clay calibration"
      ]
    end

    def infer_soil_order_regime(best_hz)
      text = [
        @soil.taxminalogy,
        @soil.component_name,
        @soil.map_unit_name,
        @soil.parent_material_kind,
        @unit&.name,
        Array(@unit&.lithology_terms).join(" ")
      ].compact.join(" ").downcase

      return :vertisol if text.match?(/\b(?:vertisol\w*|vertic\w*|smectit\w*|montmorillonit\w*|cracking\s+clay)\b/)
      return :oxisol   if text.match?(/\b(?:oxisol\w*|ferralsol\w*|laterit\w*|bauxit\w*)\b/)
      return :ultisol  if text.match?(/\b(?:ultisol\w*|acrisol\w*|lixisol\w*|kaolinit\w*|halloysit\w*|saprolit\w*)\b/)
      return :andisol  if text.match?(/\b(?:andisol\w*|andosol\w*|allophan\w*|imogolit\w*|pumic\w*|tephra\w*|volcanic\s+ash|tuff\w*)\b/)
      return :spodosol if text.match?(/\b(?:spodosol\w*|podzol\w*)\b/)
      return :aridisol if text.match?(/\b(?:aridisol\w*|calcisol\w*|gypsisol\w*)\b/)
      return :mollisol if text.match?(/\b(?:mollisol\w*|chernozem\w*|phaeozem\w*|loess\w*)\b/)
      return :alfisol  if text.match?(/\b(?:alfisol\w*|luvisol\w*)\b/)

      cec_val = (best_hz&.dig("cec_cmol_kg") || @soil.cec)&.to_f
      ph_val = (best_hz&.dig("ph") || @soil.soil_ph)&.to_f
      clay_pct = (best_hz&.dig("clay_pct") || @soil.max_clay_pct)&.to_f
      caco3_pct = (best_hz&.dig("caco3_pct") || @soil.max_caco3_pct).to_f

      if cec_val && clay_pct && clay_pct >= 10.0
        oc = (best_hz&.dig("soc_g_kg") || @soil.organic_carbon).to_f
        mineral_cec = [ cec_val - [ oc * 0.25, cec_val * 0.70 ].min, 1.0 ].max
        activity = mineral_cec / (clay_pct / 100.0)
        return :vertisol if activity >= 65.0
      end
      return :aridisol if caco3_pct >= 8.0 || (ph_val && ph_val >= 8.0)

      if @lat && @lng
        return :deltaic_nl if @lat.between?(50.8, 53.6) && @lng.between?(3.0, 7.2)
        return :glaciated  if @lat >= 54.5 && (@lng.between?(4.5, 31.6) || @lng.between?(-135.0, -52.0))
        if defined?(Clients::CsiroSlgaClient) && Clients::CsiroSlgaClient.australian_coordinates?(@lat, @lng)
          return (cec_val.to_f > 32.0 ? :vertisol : :australian)
        end
        return :oxisol if @lat.abs <= 18.0 && (ph_val.nil? || ph_val < 6.2)
        return :ultisol if @lat.abs.between?(18.0, 35.5) && ph_val.present? && ph_val < 5.8
      end

      :inceptisol
    end

    def calibrate_with_cec_and_ph!(suite, best_hz)
      cec_val = (best_hz&.dig("cec_cmol_kg") || @soil.cec)&.to_f
      ph_val = (best_hz&.dig("ph") || @soil.soil_ph)&.to_f
      clay_pct = (best_hz&.dig("clay_pct") || @soil.max_clay_pct).to_f
      if cec_val && cec_val.positive? && clay_pct >= 5.0
        oc = (best_hz&.dig("soc_g_kg") || @soil.organic_carbon).to_f
        mineral_cec = [ cec_val - [ oc * 0.25, cec_val * 0.70 ].min, 1.0 ].max
        activity = mineral_cec / (clay_pct / 100.0)

        if activity < 24.0
          suite[:kaolinite] += 16.0
          suite[:smectite] = [ suite[:smectite] - 12.0, 2.0 ].max
        elsif activity > 60.0
          suite[:smectite] += 20.0
          suite[:kaolinite] = [ suite[:kaolinite] - 12.0, 4.0 ].max
        else
          suite[:illite] += 8.0
        end
      end

      if ph_val.present?
        if ph_val < 5.3
          suite[:kaolinite] += 8.0
          suite[:smectite] = [ suite[:smectite] - 6.0, 2.0 ].max
        elsif ph_val > 7.6
          suite[:smectite] += 8.0
          suite[:kaolinite] = [ suite[:kaolinite] - 6.0, 3.0 ].max
        end
      end

      total = suite.values.sum
      return unless total.positive?

      suite.each_key { |k| suite[k] = (suite[k] / total) * 100.0 }
    end

    def glaciated_or_granitic?
      unit_terms = Array(@unit&.lithology_terms).join(" ")
      unit_terms.match?(/\b(?:granit|gneiss|pegmatit|glacial|till|arkos)\w*\b/i) ||
        (@lat.present? && @lat >= 54.5)
    end

    def classify_dominant_family(suite)
      return "Allophanic / Halloysitic Volcanic Soil" if @regime == :andisol

      if suite[:kaolinite] >= 45.0
        "1:1 Kaolinitic / Halloysitic"
      elsif suite[:smectite] >= 40.0
        "2:1 Expandable Smectitic"
      elsif suite[:chlorite] >= 18.0 && suite[:illite] >= 35.0
        "Illite–Chlorite Glacial Clay"
      else
        "2:1 Illitic / Mixed-Layer"
      end
    end

    def build_studio_note(dominant, fractions)
      case dominant
      when "Allophanic / Halloysitic Volcanic Soil"
        "Amorphous allophane/imogolite + hydrated halloysite volcanic soil — expect high water of plasticity (50–90%) and extreme irreversible drying shrinkage (>14%); pre-calcine 40–60% of the batch before throwing."
      when "1:1 Kaolinitic / Halloysitic"
        "Low drying shrinkage & high refractoriness (~#{fractions['kaolinite']}% bulk kaolinite); add ball clay or 2% bentonite if wheel plasticity feels short."
      when "2:1 Expandable Smectitic"
        "High plasticity but elevated drying-crack risk (~#{fractions['smectite']}% bulk smectite); temper with 15–25% grog, sand, or calcined clay."
      when "Illite–Chlorite Glacial Clay"
        "Post-glacial rock-flour clay (~#{fractions['illite']}% illite + ~#{fractions['chlorite']}% chlorite); K₂O/MgO/FeO flux promotes early Cone 04–6 vitrification — watch top-cone bloating."
      else
        "Balanced stoneware-style illitic workability (~#{fractions['illite']}% illite, ~#{fractions['kaolinite']}% kaolinite, ~#{fractions['quartz']}% free quartz)."
      end
    end
  end
end
