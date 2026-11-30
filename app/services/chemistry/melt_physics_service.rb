# frozen_string_literal: true

module Chemistry
  # Computes publication-grade silicate melt structure, magmatic/glaze melt viscosity,
  # and optical basicity from major + minor ceramic oxides or a Seger UMF hash:
  #
  #   1. Degree of Melt Polymerization — NBO/T (Mysen, 1983, 1988; Mills, 1993;
  #      Dell, Bray & Xiao, 1983 borosilicate B[IV] saturation):
  #      Quantifies Non-Bridging Oxygens per Tetrahedron across Si, Ti, P, and
  #      charge-balanced tetrahedral Al[IV], Fe3+[IV], and B[IV], accounting for
  #      kiln atmosphere redox (80% Fe2+ as divalent FeO modifier in Cone 10 reduction).
  #
  #   2. Non-Arrhenian Silicate Melt Viscosity — Giordano, Russell & Dingwell (2008),
  #      Earth Planet. Sci. Lett., 271(1–4), 123–134, Table 1 VFT equation:
  #        log10 η (Pa·s) = A + B / (T(K) - C),  A = -4.55
  #      Evaluated at Orton Standard Cones 04 (1060 °C), 6 (1222 °C), and 10 (1305 °C),
  #      plus glass transition temperature Tg (log10 η = 12), with explicit magmatic
  #      calibration-domain guards and borosilicate B2O3 (> 1 mol%) advisories.
  #
  #   3. Optical Basicity Λ — Duffy & Ingram (1976); Duffy (1993); Mills (1993):
  #      Oxygen-equivalent weighted Lewis electron-donor power predicting transition-metal
  #      (Fe, Cu, Co, Mn) valence and coordination color shifts in glazes and melts.
  class MeltPhysicsService
    Result = Struct.new(
      :atmosphere,
      :nbo_t,
      :raw_nbo_t,
      :free_oxygen_excess,
      :asi,
      :peraluminous,
      :polymerization_regime,
      :polymerization_label,
      :polymerization_summary,
      :grd_applicable,
      :grd_out_of_domain_reason,
      :grd_warnings,
      :boron_outside_grd_domain,
      :b2o3_mol_pct,
      :vft_a,
      :vft_b,
      :vft_c,
      :tg_celsius,
      :tg_kelvin,
      :fragility_m,
      :fragility_regime,
      :fragility_label,
      :fragility_guidance,
      :cone_viscosities,
      :target_cone,
      :target_cone_log10_eta,
      :viscosity_regime_label,
      :optical_basicity,
      :basicity_regime_label,
      :chromophore_guidance,
      keyword_init: true
    ) do
      def log10_eta_at_celsius(temp_c)
        return nil unless grd_applicable && vft_b && vft_c

        denom = (temp_c.to_f + 273.15) - vft_c
        return nil unless denom > 25.0

        ((vft_a || -4.55) + (vft_b / denom)).round(3)
      end
    end

    VOLATILE_KEYS = %w[LOI SO3 F].freeze
    MOLAR_WEIGHTS = CeramicOxides::ALL_OXIDE_MOLAR_WEIGHTS.merge("FeO" => 71.84).freeze
    REDUCTION_FEO_FRACTION = Chemistry::UmfCalculator::REDUCTION_FEO_MOLAR_FRACTION
    VFT_A = -4.55

    ORTON_CONES = {
      "06" => { label: "Cone 06", temp_c: 999.0,  temp_k: 1272.15 }.freeze,
      "04" => { label: "Cone 04", temp_c: 1060.0, temp_k: 1333.15 }.freeze,
      "6"  => { label: "Cone 6",  temp_c: 1222.0, temp_k: 1495.15 }.freeze,
      "10" => { label: "Cone 10", temp_c: 1305.0, temp_k: 1578.15 }.freeze,
      "12" => { label: "Cone 12", temp_c: 1326.0, temp_k: 1599.15 }.freeze
    }.freeze

    DIVALENT_MODIFIER_OXIDES = %w[CaO MgO SrO BaO ZnO MnO FeO CuO CoO NiO].freeze
    MONOVALENT_MODIFIER_OXIDES = %w[Na2O K2O Li2O].freeze

    # Duffy & Ingram (1976), Duffy (1993), Mills (1993), Dimitrov & Sakka (1996)
    # [stoichiometric oxygens per oxide formula unit, individual oxide optical basicity Λ_i]
    OPTICAL_BASICITY_SPECS = {
      "K2O"   => [ 1, 1.40 ],
      "Na2O"  => [ 1, 1.15 ],
      "BaO"   => [ 1, 1.15 ],
      "SrO"   => [ 1, 1.10 ],
      "Li2O"  => [ 1, 1.00 ],
      "CaO"   => [ 1, 1.00 ],
      "CuO"   => [ 1, 0.89 ],
      "CoO"   => [ 1, 0.85 ],
      "ZrO2"  => [ 2, 0.82 ],
      "NiO"   => [ 1, 0.80 ],
      "MgO"   => [ 1, 0.78 ],
      "SnO2"  => [ 2, 0.75 ],
      "Cr2O3" => [ 3, 0.70 ],
      "CeO2"  => [ 2, 0.65 ],
      "Pr2O3" => [ 3, 0.65 ],
      "TiO2"  => [ 2, 0.61 ],
      "Al2O3" => [ 3, 0.60 ],
      "MnO"   => [ 1, 0.59 ],
      "ZnO"   => [ 1, 0.58 ],
      "V2O5"  => [ 5, 0.54 ],
      "FeO"   => [ 1, 0.51 ],
      "Fe2O3" => [ 3, 0.48 ],
      "SiO2"  => [ 2, 0.48 ],
      "B2O3"  => [ 3, 0.42 ],
      "P2O5"  => [ 5, 0.40 ]
    }.freeze

    def self.call(umf_or_oxides = nil, oxides: nil, minor_oxides: nil, atmosphere: "oxidation", target_cone: nil, **inline_oxides)
      merged_arg = if umf_or_oxides.nil? && inline_oxides.any?
        inline_oxides
      else
        umf_or_oxides
      end
      new(
        merged_arg,
        oxides: oxides,
        minor_oxides: minor_oxides,
        atmosphere: atmosphere,
        target_cone: target_cone
      ).call
    end

    def initialize(umf_or_oxides = nil, oxides: nil, minor_oxides: nil, atmosphere: "oxidation", target_cone: nil)
      @umf_or_oxides = umf_or_oxides
      @explicit_oxides = oxides
      @explicit_minor_oxides = minor_oxides
      atm = atmosphere.to_s.strip.downcase
      @atmosphere = atm == "reduction" ? "reduction" : "oxidation"
      @target_cone = target_cone.to_s.strip.presence
    end

    def call
      fired_wt, fluorine_wt = resolve_anhydrous_weights
      return empty_result if fired_wt.empty?

      n_ox = compute_redox_oxide_moles(fired_wt)
      nbo_data = compute_nbo_t(n_ox)
      grd_data = compute_giordano_viscosity(fired_wt, n_ox, fluorine_wt, nbo_data)
      ob_val, ob_label, ob_guidance = compute_optical_basicity(n_ox)

      Result.new(
        atmosphere: @atmosphere,
        nbo_t: nbo_data[:nbo_t],
        raw_nbo_t: nbo_data[:raw_nbo_t],
        free_oxygen_excess: nbo_data[:free_oxygen_excess],
        asi: nbo_data[:asi],
        peraluminous: nbo_data[:peraluminous],
        polymerization_regime: nbo_data[:regime],
        polymerization_label: nbo_data[:label],
        polymerization_summary: nbo_data[:summary],
        grd_applicable: grd_data[:applicable],
        grd_out_of_domain_reason: grd_data[:out_of_domain_reason],
        grd_warnings: grd_data[:warnings],
        boron_outside_grd_domain: grd_data[:boron_outside],
        b2o3_mol_pct: grd_data[:b2o3_mol_pct],
        vft_a: VFT_A,
        vft_b: grd_data[:vft_b],
        vft_c: grd_data[:vft_c],
        tg_celsius: grd_data[:tg_celsius],
        tg_kelvin: grd_data[:tg_kelvin],
        fragility_m: grd_data[:fragility_m],
        fragility_regime: grd_data[:fragility_regime],
        fragility_label: grd_data[:fragility_label],
        fragility_guidance: grd_data[:fragility_guidance],
        cone_viscosities: grd_data[:cone_viscosities],
        target_cone: @target_cone,
        target_cone_log10_eta: grd_data[:target_cone_log10_eta],
        viscosity_regime_label: grd_data[:viscosity_regime_label],
        optical_basicity: ob_val,
        basicity_regime_label: ob_label,
        chromophore_guidance: ob_guidance
      )
    end

    private

    def resolve_anhydrous_weights
      raw = if @explicit_oxides.is_a?(Hash) && @explicit_oxides.any?
        merge_hashes(@explicit_oxides, @explicit_minor_oxides)
      elsif umf_hash?(@umf_or_oxides)
        umf_to_weights(@umf_or_oxides)
      elsif @umf_or_oxides.is_a?(Hash) && @umf_or_oxides.any?
        merge_hashes(@umf_or_oxides, @explicit_minor_oxides)
      else
        {}
      end

      fluorine_wt = positive_float(raw["F"])
      fired = raw.each_with_object({}) do |(k, v), acc|
        key = k.to_s
        next if VOLATILE_KEYS.include?(key)
        next unless MOLAR_WEIGHTS.key?(key)

        num = positive_float(v)
        acc[key] = num if num.positive?
      end

      total = fired.values.sum
      return [ {}, 0.0 ] unless total.positive?

      scale = 100.0 / total
      [ fired.transform_values { |v| v * scale }, fluorine_wt * scale ]
    end

    def compute_redox_oxide_moles(fired_wt)
      moles = Hash.new(0.0)
      fired_wt.each do |ox, wt|
        moles[ox] = wt / MOLAR_WEIGHTS.fetch(ox)
      end

      # Idempotent reduction partitioning: only partition Fe2O3 -> FeO if not already reduced
      if @atmosphere == "reduction" && moles["FeO"].zero? && moles["Fe2O3"].positive?
        fe2o3_raw = moles["Fe2O3"]
        moles["FeO"] = 2.0 * REDUCTION_FEO_FRACTION * fe2o3_raw
        moles["Fe2O3"] = (1.0 - REDUCTION_FEO_FRACTION) * fe2o3_raw
      end

      moles
    end

    def compute_nbo_t(n_ox)
      n_si = n_ox["SiO2"]
      n_ti = n_ox["TiO2"]
      n_p  = 2.0 * n_ox["P2O5"]

      n_al  = 2.0 * n_ox["Al2O3"]
      n_fe3 = 2.0 * n_ox["Fe2O3"]
      n_b   = 2.0 * n_ox["B2O3"]

      n_m1 = 2.0 * MONOVALENT_MODIFIER_OXIDES.sum { |ox| n_ox[ox] }
      n_m2 = DIVALENT_MODIFIER_OXIDES.sum { |ox| n_ox[ox] }
      q_mod = n_m1 + (2.0 * n_m2)

      # True petrological Shand (1943) Aluminum Saturation Index (redox-invariant, MgO/FeO-free):
      # ASI = molar Al2O3 / (CaO* + Na2O + K2O + Li2O), subtracting fluorapatite CaO.
      n_cao_sil = [ n_ox["CaO"] - ((10.0 / 3.0) * n_ox["P2O5"]), 0.0 ].max
      asi_denom = n_cao_sil + n_ox["Na2O"] + n_ox["K2O"] + n_ox["Li2O"]
      asi = if asi_denom.positive?
        (n_ox["Al2O3"] / asi_denom).round(3)
      else
        n_ox["Al2O3"].positive? ? 99.9 : 0.0
      end
      peraluminous = n_ox["Al2O3"].positive? && (asi_denom <= 0.0 || (n_ox["Al2O3"] / asi_denom) > 1.01)

      # Exact topological oxygen-charge pool for tetrahedral network balance (Mysen & Richet, 2005):
      # Pentavalent P5+ (O=PO3/2) contributes +1 charge per P atom, simultaneously satisfying
      # AlPO4 berlinite (NBO/T = 0.000) and Ca3(PO4)2 orthophosphate (NBO/T = 4.000).
      q_tet_avail = q_mod + n_p

      al_iv = [ n_al, q_tet_avail ].min
      q1 = [ q_tet_avail - al_iv, 0.0 ].max

      fe3_iv = [ n_fe3, q1 ].min
      q2 = [ q1 - fe3_iv, 0.0 ].max

      b_iv = if n_ox["B2O3"].positive? && q2.positive?
        n4_max = [ 0.5 + (n_ox["SiO2"] / (16.0 * n_ox["B2O3"])), 1.0 ].min
        [ n_b * n4_max, q2 ].min
      else
        0.0
      end
      q_nbo = [ q2 - b_iv, 0.0 ].max

      t_total = n_si + n_ti + n_p + al_iv + fe3_iv + b_iv
      if t_total.positive?
        raw_nbo_t = q_nbo / t_total
        clamped_nbo_t = raw_nbo_t.clamp(0.0, 4.0).round(3)
        free_ox = raw_nbo_t > 4.0
        regime, label, summary = classify_nbo_t(clamped_nbo_t, free_ox)
      elsif q_nbo.positive?
        raw_nbo_t = 4.0
        clamped_nbo_t = 4.0
        free_ox = true
        regime = :non_silicate_modifier
        label = "Non-Silicate Oxide / Carbonate Modifier"
        summary = "Zero tetrahedral network formers (SiO₂/Al₂O₃/B₂O₃ = 0); acts as pure O²⁻ network-modifying flux when blended with silica."
      else
        raw_nbo_t = 0.0
        clamped_nbo_t = 0.0
        free_ox = false
        regime, label, summary = classify_nbo_t(0.0, false)
      end

      {
        nbo_t: clamped_nbo_t,
        raw_nbo_t: raw_nbo_t.round(3),
        free_oxygen_excess: free_ox,
        asi: asi,
        peraluminous: peraluminous,
        regime: regime,
        label: label,
        summary: summary
      }
    end

    def classify_nbo_t(nbo_t, free_ox)
      if nbo_t < 0.15
        [
          :polymerized_tectosilicate,
          "Highly Polymerized Tectosilicate",
          "Stiff 3D aluminosilicate network (Q⁴–Q³); high melt viscosity and slow bubble healing unless fluxed."
        ]
      elsif nbo_t <= 0.45
        [
          :stoneware_glaze_corridor,
          "Stoneware Glaze Corridor",
          "Balanced network connectivity (NBO/T 0.15–0.45) — prime structural window for durable Cone 6–10 stoneware glazes."
        ]
      elsif nbo_t <= 1.0
        [
          :fluid_depolymerized,
          "Fluid Depolymerized Melt",
          "Depolymerized basaltic/ash-type silicate melt — active crystal growth, phase separation, and fluid glaze movement."
        ]
      else
        extra = free_ox ? " with excess free O²⁻ modifier ions" : ""
        [
          :runny_depolymerized,
          "Runny Ash / Orthosilicate Melt",
          "Strongly depolymerized chain/monomer melt (NBO/T > 1.0#{extra}) — high risk of footring running and devitrification."
        ]
      end
    end

    # Exact Giordano, Russell & Dingwell (2008, EPSL 271:123–134, Table 1) VFT viscosity model
    def compute_giordano_viscosity(fired_wt, n_ox, fluorine_wt, nbo_data)
      total_fired_moles = n_ox.values.sum
      b2o3_mol_pct = total_fired_moles.positive? ? ((n_ox["B2O3"] / total_fired_moles) * 100.0).round(2) : 0.0
      minor_flux_mol_pct = total_fired_moles.positive? ? (((n_ox["Li2O"] + n_ox["SrO"] + n_ox["BaO"] + n_ox["ZnO"]) / total_fired_moles) * 100.0).round(2) : 0.0
      boron_outside = b2o3_mol_pct > 1.0
      warnings = []

      sio2_wt = fired_wt["SiO2"].to_f
      al2o3_wt = fired_wt["Al2O3"].to_f
      cao_wt = fired_wt["CaO"].to_f
      mgo_wt = fired_wt["MgO"].to_f

      out_reason = if sio2_wt < 35.0
        "Anhydrous SiO₂ (#{format('%.1f%%', sio2_wt)}) is below Giordano et al. (2008) silicate magma domain (≥35 wt%)."
      elsif sio2_wt > 85.0
        "Anhydrous SiO₂ (#{format('%.1f%%', sio2_wt)}) exceeds Giordano et al. (2008) calibration ceiling (≤85 wt%)."
      elsif al2o3_wt > 26.0
        "Anhydrous Al₂O₃ (#{format('%.1f%%', al2o3_wt)}) is a sub-liquidus refractory clay/mullite body (>26 wt% GRD08 limit)."
      elsif nbo_data[:peraluminous] && nbo_data[:asi] > 1.60
        "Strongly peraluminous clay/mullite body (ASI #{format('%.2f', nbo_data[:asi])} > 1.60): sub-liquidus crystal–melt assemblage outside Giordano et al. (2008) magmatic liquid domain."
      elsif mgo_wt > 30.0
        "Anhydrous MgO (#{format('%.1f%%', mgo_wt)}) exceeds Giordano et al. (2008) magmatic liquid calibration ceiling (≤30 wt%; sub-liquidus talc/ultramafic solid at kiln temperatures)."
      elsif cao_wt > 32.0
        "Anhydrous CaO (#{format('%.1f%%', cao_wt)}) exceeds Giordano et al. (2008) magmatic calibration domain (≤32 wt%)."
      end

      return non_applicable_grd(out_reason, boron_outside, b2o3_mol_pct) if out_reason

      # Build 12-component GRD molar vector (all iron pooled as FeO(T))
      grd_moles = {
        "SiO2"   => n_ox["SiO2"],
        "TiO2"   => n_ox["TiO2"],
        "Al2O3"  => n_ox["Al2O3"],
        "FeOT"   => n_ox["FeO"] + (2.0 * n_ox["Fe2O3"]),
        "MnO"    => n_ox["MnO"],
        "MgO"    => n_ox["MgO"],
        "CaO"    => n_ox["CaO"],
        "Na2O"   => n_ox["Na2O"],
        "K2O"    => n_ox["K2O"],
        "P2O5"   => n_ox["P2O5"],
        "H2O"    => 0.0,
        "F2O_1"  => fluorine_wt.positive? ? (fluorine_wt / 37.997) : 0.0
      }
      grd_sum = grd_moles.values.sum
      return non_applicable_grd("Insufficient silicate oxides for VFT calculation.", boron_outside, b2o3_mol_pct) unless grd_sum.positive?

      m = grd_moles.transform_values { |v| (v / grd_sum) * 100.0 }
      sio2  = m["SiO2"]
      tio2  = m["TiO2"]
      al2o3 = m["Al2O3"]
      feot  = m["FeOT"]
      mno   = m["MnO"]
      mgo   = m["MgO"]
      cao   = m["CaO"]
      na2o  = m["Na2O"]
      k2o   = m["K2O"]
      p2o5  = m["P2O5"]
      h2o   = m["H2O"]
      f2o_1 = m["F2O_1"]

      ta = tio2 + al2o3
      fm = feot + mno + mgo
      nk = na2o + k2o
      v  = h2o + f2o_1

      vft_b = (159.6 * (sio2 + tio2)) +
              (-173.3 * al2o3) +
              (72.1 * (feot + mno + p2o5)) +
              (75.7 * mgo) +
              (-39.0 * cao) +
              (-84.1 * (na2o + v)) +
              (141.5 * (v + Math.log(1.0 + h2o))) +
              (-2.43 * (sio2 + tio2) * fm) +
              (-0.91 * (sio2 + ta + p2o5) * (nk + h2o)) +
              (17.6 * al2o3 * nk)

      vft_c = (2.75 * sio2) +
              (15.7 * ta) +
              (8.3 * fm) +
              (10.2 * cao) +
              (-12.3 * nk) +
              (-99.5 * Math.log(1.0 + v)) +
              (0.30 * (al2o3 + fm + cao - p2o5) * (nk + v))

      if vft_b <= 0.0 || (1333.15 - vft_c) <= 50.0
        return non_applicable_grd("Composition falls outside VFT convergence bounds.", boron_outside, b2o3_mol_pct)
      end

      if boron_outside
        warnings << "Contains #{format('%.1f', b2o3_mol_pct)} mol% B₂O₃ (>1.0 mol%): outside Giordano et al. (2008) boron-free magma calibration; B₂O₃ lowers effective Cone 04–6 borosilicate viscosity by ~0.5–1.2 log₁₀ Pa·s (Lakatos et al., 1976)."
      end
      if minor_flux_mol_pct > 2.0
        warnings << "Contains #{format('%.1f', minor_flux_mol_pct)} mol% non-magmatic ceramic modifiers (Li₂O/SrO/BaO/ZnO), which lower viscosity below the 10-oxide silicate backbone."
      end
      if nbo_data[:peraluminous] && nbo_data[:asi] > 1.30
        warnings << "Strongly peraluminous (ASI #{format('%.2f', nbo_data[:asi])}): values reflect hypothetical superliquidus melt; raw clay bodies remain crystal-bearing (mullite + quartz) at Cone 6–10."
      end

      cone_visc = ORTON_CONES.each_with_object({}) do |(cone_key, spec), acc|
        acc[cone_key] = (VFT_A + (vft_b / (spec[:temp_k] - vft_c))).round(2)
      end
      tg_k = vft_c + (vft_b / (12.0 - VFT_A))
      tg_c = (tg_k - 273.15).round(1)

      # Angell (1995, Science 267:1924-1935) / Giordano & Dingwell (2003, EPSL 208:337-349)
      # kinetic melt fragility (steepness) index at Tg: m = d(log10 eta)/d(Tg/T)|_{T=Tg} = B*Tg / (Tg - C)^2
      frag_m = ((vft_b * tg_k) / ((tg_k - vft_c)**2)).round(1)
      frag_regime, frag_label, frag_guidance = classify_fragility(frag_m)

      ref_cone = ORTON_CONES.key?(@target_cone) ? @target_cone : "10"
      target_eta = cone_visc[ref_cone]

      {
        applicable: true,
        out_of_domain_reason: nil,
        warnings: warnings,
        boron_outside: boron_outside,
        b2o3_mol_pct: b2o3_mol_pct,
        vft_b: vft_b.round(1),
        vft_c: vft_c.round(1),
        tg_celsius: tg_c,
        tg_kelvin: tg_k.round(1),
        fragility_m: frag_m,
        fragility_regime: frag_regime,
        fragility_label: frag_label,
        fragility_guidance: frag_guidance,
        cone_viscosities: cone_visc,
        target_cone_log10_eta: ORTON_CONES.key?(@target_cone) ? cone_visc[@target_cone] : nil,
        viscosity_regime_label: classify_viscosity_regime(target_eta, ref_cone)
      }
    end

    def non_applicable_grd(reason, boron_outside, b2o3_mol_pct)
      {
        applicable: false,
        out_of_domain_reason: reason,
        warnings: [],
        boron_outside: boron_outside,
        b2o3_mol_pct: b2o3_mol_pct,
        vft_b: nil,
        vft_c: nil,
        tg_celsius: nil,
        tg_kelvin: nil,
        fragility_m: nil,
        fragility_regime: nil,
        fragility_label: nil,
        fragility_guidance: nil,
        cone_viscosities: nil,
        target_cone_log10_eta: nil,
        viscosity_regime_label: "Sub-Liquidus / Outside GRD08 Domain"
      }
    end

    def classify_fragility(frag_m)
      if frag_m < 30.0
        [
          :strong,
          "Strong Melt (Arrhenian)",
          "Low kinetic fragility (m < 30): polymerized tectosilicate network with gradual viscosity change across kiln cones and wide firing tolerance."
        ]
      elsif frag_m < 38.0
        [
          :intermediate,
          "Intermediate Melt",
          "Balanced aluminosilicate kinetic fragility (m 30–38): controlled softening and reliable bubble healing across stoneware firing schedules."
        ]
      else
        [
          :fragile,
          "Fragile Melt (Non-Arrhenian)",
          "High kinetic fragility (m ≥ 38): steep non-Arrhenian viscosity drop above Tg — fluid melt mobility and footring run sensitivity if overfired."
        ]
      end
    end

    def classify_viscosity_regime(eta, cone_key)
      return nil if eta.nil?

      if eta < 2.3
        "Runny / Off-Pot Melt at Cone #{cone_key} (<2.3 log Pa·s)"
      elsif eta <= 4.0
        "Mature Glaze Melt Window at Cone #{cone_key} (2.3–4.0 log Pa·s)"
      elsif eta <= 5.2
        "Stiff / High-Viscosity Melt at Cone #{cone_key} (4.0–5.2 log Pa·s)"
      else
        "Sintered / Unmelted Framework at Cone #{cone_key} (>5.2 log Pa·s)"
      end
    end

    def compute_optical_basicity(n_ox)
      weighted_sum = 0.0
      oxygen_sum = 0.0

      n_ox.each do |ox, moles|
        next unless moles.positive?

        spec = OPTICAL_BASICITY_SPECS[ox]
        next unless spec

        z_o, lambda_i = spec
        ox_equiv = moles * z_o
        weighted_sum += ox_equiv * lambda_i
        oxygen_sum += ox_equiv
      end

      return [ nil, "Unclassified", nil ] unless oxygen_sum.positive?

      lambda_val = (weighted_sum / oxygen_sum).round(3)
      if lambda_val < 0.54
        [
          lambda_val,
          "Acidic Silicate–Borosilicate (Λ < 0.54)",
          "Low O²⁻ electron-donor basicity — favors cool blue-green Fe²⁺ celadon, grass-green Cu²⁺, and octahedral Co²⁺."
        ]
      elsif lambda_val <= 0.58
        [
          lambda_val,
          "Intermediate Aluminosilicate Window (0.54–0.58)",
          "Classic stoneware optical basicity — tetrahedral royal-blue Co²⁺, olive-celadon Fe²⁺/Fe³⁺, and teal-green Cu²⁺."
        ]
      else
        [
          lambda_val,
          "Basic Alkali / Alkaline-Earth Melt (Λ > 0.58)",
          "High O²⁻ electron-donor basicity — shifts Cu²⁺ toward alkaline turquoise, Mn³⁺ toward plum-purple, and Fe³⁺ toward warm amber/tenmoku."
        ]
      end
    end

    def umf_hash?(input)
      return false unless input.is_a?(Hash)

      s = input.transform_keys(&:to_s)
      s["oxides"].is_a?(Hash) && (s.key?("flux_total") || s["fluxes"].is_a?(Hash))
    end

    def umf_to_weights(umf)
      umf.transform_keys(&:to_s).fetch("oxides", {}).transform_keys(&:to_s).each_with_object({}) do |(ox, mol), acc|
        mw = MOLAR_WEIGHTS[ox]
        val = positive_float(mol)
        acc[ox] = val * mw if mw && val.positive?
      end
    end

    def merge_hashes(majors, minors)
      base = majors.transform_keys(&:to_s)
      extra = minors.is_a?(Hash) ? minors.transform_keys(&:to_s) : {}
      base.merge(extra)
    end

    def positive_float(value)
      return 0.0 if value.nil?

      num = Float(value)
      num.nan? || num.infinite? || num <= 0.0 ? 0.0 : num
    rescue ArgumentError, TypeError
      0.0
    end

    def empty_result
      Result.new(
        atmosphere: @atmosphere,
        nbo_t: 0.0,
        raw_nbo_t: 0.0,
        free_oxygen_excess: false,
        asi: 0.0,
        peraluminous: false,
        polymerization_regime: :polymerized_tectosilicate,
        polymerization_label: "Insufficient Data",
        polymerization_summary: "No non-volatile silicate oxides supplied.",
        grd_applicable: false,
        grd_out_of_domain_reason: "No oxide data.",
        grd_warnings: [],
        boron_outside_grd_domain: false,
        b2o3_mol_pct: 0.0,
        vft_a: VFT_A,
        vft_b: nil,
        vft_c: nil,
        tg_celsius: nil,
        tg_kelvin: nil,
        fragility_m: nil,
        fragility_regime: nil,
        fragility_label: nil,
        fragility_guidance: nil,
        cone_viscosities: nil,
        target_cone: @target_cone,
        target_cone_log10_eta: nil,
        viscosity_regime_label: nil,
        optical_basicity: nil,
        basicity_regime_label: nil,
        chromophore_guidance: nil
      )
    end
  end
end
