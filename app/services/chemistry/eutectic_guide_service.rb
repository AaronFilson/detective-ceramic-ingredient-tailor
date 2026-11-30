# frozen_string_literal: true

module Chemistry
  # Analyzes a wild sample or glaze blend against high-temperature silicate phase
  # equilibria to bridge determinative petrology with practical rock-glaze formulation:
  #   1. CAS (1170 °C) Anorthite–Wollastonite–Tridymite Eutectic (23.25% CaO, 14.75% Al2O3, 62.0% SiO2)
  #   2. KAS (985 °C) Alkali-Aluminosilicate Viscosity Paradox (ASI ~1.0, NBO/T ~0 -> stiff bead unless CaO added)
  #   3. Single-Stone Mafic / Slip Cotectic Window (flood basalt & glacial lake slip solo glazes)
  #   4. Nanoscale Liquid–Liquid Phase Separation (Vivianite/Bone-Ash P2O5 & Rutile TiO2 Rayleigh/Jun blue)
  class EutecticGuideService
    # Rankin & Wright (1915) / Osborn & Muan (1960) CaO-Al2O3-SiO2 ternary eutectic (1170 °C)
    CAS_EUTECTIC = { "CaO" => 23.25, "Al2O3" => 14.75, "SiO2" => 62.00 }.freeze

    Result = Struct.new(
      :regime_key,
      :regime_label,
      :cas_distance_wt_pct,
      :cas_projection,
      :recommended_whiting_pct,
      :recommended_sample_pct,
      :solo_glaze_viable,
      :immiscibility_signal,
      :headline,
      :explanation,
      keyword_init: true
    )

    def self.call(oxides_hash, minor_oxides: nil, material_category: "wild_clay")
      new(oxides_hash, minor_oxides: minor_oxides, material_category: material_category).call
    end

    def initialize(oxides_hash, minor_oxides: nil, material_category: "wild_clay")
      @raw_oxides = (oxides_hash.is_a?(Hash) ? oxides_hash : {}).transform_keys(&:to_s)
      @minor_oxides = (minor_oxides.is_a?(Hash) ? minor_oxides : {}).transform_keys(&:to_s)
      @material_category = material_category.to_s
    end

    def call
      norm = CeramicOxides.normalize(@raw_oxides)
      return nil if norm.nil?

      fired_keys = CeramicOxides::KEYS - [ "LOI" ]
      fired_sum = fired_keys.sum { |k| norm[k].to_f }
      return nil unless fired_sum.positive?

      anh = fired_keys.each_with_object({}) { |k, h| h[k] = (norm[k].to_f / fired_sum) * 100.0 }
      sio2 = anh["SiO2"]
      al2o3 = anh["Al2O3"]
      fe2o3 = anh["Fe2O3"]
      ro_wt = anh["CaO"] + anh["MgO"]
      r2o_wt = anh["Na2O"] + anh["K2O"] + @minor_oxides["Li2O"].to_f
      p2o5 = anh["P2O5"]
      tio2 = anh["TiO2"]

      # Project (RO+R2O+FeO_eq, Al2O3, SiO2) onto normalized CAS-equivalent ternary
      eff_ca = anh["CaO"] + (anh["MgO"] * 1.39) + (r2o_wt * 0.65) + (fe2o3 * 0.45)
      cas_sum = [ eff_ca + al2o3 + sio2, 1.0 ].max
      proj = {
        ca_eq: ((eff_ca / cas_sum) * 100.0).round(1),
        al2o3: ((al2o3 / cas_sum) * 100.0).round(1),
        sio2: ((sio2 / cas_sum) * 100.0).round(1)
      }
      cas_dist = Math.sqrt(
        ((proj[:ca_eq] - CAS_EUTECTIC["CaO"])**2 +
         (proj[:al2o3] - CAS_EUTECTIC["Al2O3"])**2 +
         (proj[:sio2] - CAS_EUTECTIC["SiO2"])**2) / 3.0
      ).round(1)

      whiting_pct = estimate_whiting_addition_pct(norm)
      sample_pct = 100 - whiting_pct

      immiscibility = detect_immiscibility(p2o5: p2o5, tio2: tio2, ro_wt: ro_wt, fe2o3: fe2o3, b2o3: @minor_oxides["B2O3"].to_f)

      if @material_category == "wood_ash" || (anh["CaO"] >= 28.0 && sio2 < 45.0)
        Result.new(
          regime_key: :high_ro_ash_flux,
          regime_label: "Silica-Deficient Alkaline-Earth Flux (CAS CaO Apex)",
          cas_distance_wt_pct: cas_dist,
          cas_projection: proj,
          recommended_whiting_pct: 0,
          recommended_sample_pct: 40,
          solo_glaze_viable: false,
          immiscibility_signal: immiscibility,
          headline: "Blend 30–50% with Feldspar, Granite, or Siliceous Wild Clay",
          explanation: "High CaO/MgO/K₂O ash supplies the alkaline-earth flux needed to pull polymerized feldspars and clays into the 1170 °C CaO–Al₂O₃–SiO₂ eutectic."
        )
      elsif sio2.between?(45.0, 59.5) && (fe2o3 + ro_wt + r2o_wt) >= 21.0 && al2o3.between?(11.0, 19.5)
        Result.new(
          regime_key: :single_stone_cotectic,
          regime_label: "Natural Single-Stone Cotectic Glaze (Cone 8–10)",
          cas_distance_wt_pct: cas_dist,
          cas_projection: proj,
          recommended_whiting_pct: whiting_pct,
          recommended_sample_pct: sample_pct,
          solo_glaze_viable: true,
          immiscibility_signal: immiscibility,
          headline: "Melts Solo at Cone 8–10 (Tenmoku / Kaki / Slip Glaze)",
          explanation: "Sits near the natural plagioclase–pyroxene–Fe-oxide cotectic (~1150–1215 °C) with depolymerized NBO/T — fires as a 100% single-material glaze, or add #{whiting_pct}% Whiting/Wood Ash to lower melt viscosity further."
        )
      elsif ((sio2 >= 62.0 && r2o_wt >= 5.5) || (sio2 >= 57.5 && r2o_wt >= 8.0)) && ro_wt < 5.0
        Result.new(
          regime_key: :kas_viscosity_paradox,
          regime_label: "985 °C Alkali-Aluminosilicate Viscosity Paradox (High-Polymerization Feldspar / Nepheline Syenite)",
          cas_distance_wt_pct: cas_dist,
          cas_projection: proj,
          recommended_whiting_pct: whiting_pct,
          recommended_sample_pct: sample_pct,
          solo_glaze_viable: false,
          immiscibility_signal: immiscibility,
          headline: "Try #{sample_pct}% Sample + #{whiting_pct}% Whiting / Washed Wood Ash for Cone 10 CAS Eutectic",
          explanation: "Although near the 985 °C K₂O/Na₂O–Al₂O₃–SiO₂ eutectic, alkali ions charge-balance tetrahedral [AlO₄]⁻ (ASI ≈ 1, NBO/T ≈ 0), yielding a stiff snow-like bead (log₁₀ η ≈ 6 Pa·s). Adding ~#{whiting_pct}% CaCO₃ or wood ash crosses into the fluid 1170 °C CaO–Al₂O₃–SiO₂ eutectic!"
        )
      elsif cas_dist <= 6.5
        Result.new(
          regime_key: :near_cas_eutectic,
          regime_label: "Inside 1170 °C CaO–Al₂O₃–SiO₂ (CAS) Eutectic Trough",
          cas_distance_wt_pct: cas_dist,
          cas_projection: proj,
          recommended_whiting_pct: whiting_pct,
          recommended_sample_pct: sample_pct,
          solo_glaze_viable: true,
          immiscibility_signal: immiscibility,
          headline: "Near-Eutectic Stoneware Melt (#{cas_dist} wt% from 1170 °C CAS Trough)",
          explanation: "Balanced CaO/MgO + Al₂O₃ + SiO₂ sits close to the 1170 °C anorthite–wollastonite–tridymite eutectic (1.00 CaO : 0.35 Al₂O₃ : 2.48 SiO₂), promoting smooth high-fire melting."
        )
      else
        Result.new(
          regime_key: :refractory_silicate_body,
          regime_label: "Refractory / Sub-Liquidus Aluminosilicate (Needs RO / Boron Flux)",
          cas_distance_wt_pct: cas_dist,
          cas_projection: proj,
          recommended_whiting_pct: whiting_pct,
          recommended_sample_pct: sample_pct,
          solo_glaze_viable: false,
          immiscibility_signal: immiscibility,
          headline: "Stoneware Body or Blend #{sample_pct}% Sample + #{whiting_pct}% Whiting/Ash (Cone 10)",
          explanation: "High Al₂O₃ + SiO₂ keeps this material sub-liquidus solo; use directly as a clay body (if plastic) or flux with ~#{whiting_pct}% Whiting/Wood Ash (Cone 10) or Ferro Frit 3134 (Cone 6) to enter the CAS glaze field."
        )
      end
    end

    private

    # Estimates weight % Whiting (CaCO3, 56% CaO) needed with (100 - w)% sample
    # to drive projected anhydrous CaO_eq near ~21% (1170 °C CAS eutectic trough).
    def estimate_whiting_addition_pct(norm)
      sample_fired_factor = [ (100.0 - norm["LOI"].to_f) / 100.0, 0.2 ].max
      sample_ca_eq = norm["CaO"].to_f + (norm["MgO"].to_f * 1.39) + ((norm["Na2O"].to_f + norm["K2O"].to_f) * 0.45)
      best_w = 20
      best_err = Float::INFINITY

      (0..45).step(5) do |w|
        s = 100 - w
        total_fired = (s * sample_fired_factor) + (w * 0.56)
        next unless total_fired.positive?

        ca_pct = (((s * (sample_ca_eq / 100.0)) + (w * 0.56)) / total_fired) * 100.0
        err = (ca_pct - 21.5).abs
        if err < best_err
          best_err = err
          best_w = w
        end
      end
      best_w.clamp(10, 40)
    end

    def detect_immiscibility(p2o5:, tio2:, ro_wt:, fe2o3:, b2o3:)
      if p2o5 >= 0.8 && (ro_wt >= 4.0 || fe2o3 >= 1.0)
        "Phosphate Liquid–Liquid Immiscibility (P₂O₅ #{format('%.2f%%', p2o5)} — Vivianite / Wood-Ash Song Jun Rayleigh-Blue Opalescence Potential)"
      elsif tio2 >= 1.5
        "Titania Phase-Separation & Rutile Crystallization Potential (TiO₂ #{format('%.2f%%', tio2)} — Floating Blue / Variegated Oatmeal)"
      elsif b2o3 >= 4.0 && ro_wt >= 6.0
        "Borosilicate Micro-Emulsion Opalescence Window (B₂O₃ + CaO/MgO)"
      end
    end
  end
end
