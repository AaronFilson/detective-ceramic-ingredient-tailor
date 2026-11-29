# frozen_string_literal: true

require "json"

module Chemistry
  # Computes a non-negative least-squares (NNLS) "Synthetic Studio Twin" control
  # recipe from commercial ceramic studio raw materials (`EPK Kaolin`, `Silica`,
  # `Custer Feldspar`, `Minspar 200`, `Nepheline Syenite`, `Whiting`, `Dolomite`,
  # `Talc`, `Red Iron Oxide`, and `Rutile`) that reproduces a field sample's
  # 10-oxide volatile-free fired chemistry, along with the exact LOI-compensated
  # gram substitution weight per 100 g of wild material.
  class SyntheticTwinService
    FIRED_KEYS = (CeramicOxides::KEYS - [ "LOI" ]).freeze

    OXIDE_WEIGHTS = {
      "SiO2"  => 1.0,
      "Al2O3" => 1.25,
      "Fe2O3" => 1.25,
      "CaO"   => 1.25,
      "MgO"   => 1.25,
      "Na2O"  => 1.4,
      "K2O"   => 1.4,
      "TiO2"  => 1.3,
      "P2O5"  => 0.8,
      "MnO"   => 0.8
    }.freeze

    STOCK_BASIS_KEYS = %w[
      epk_kaolin
      silica
      custer_feldspar
      minspar_200
      nepheline_syenite
      whiting
      dolomite
      talc
      red_iron_oxide
    ].freeze

    AUXILIARY_RUTILE = Chemistry::StockMaterialsCatalog::StockMaterial.new(
      key: "rutile",
      title: "Rutile (TiO2)",
      role: "stabilizer",
      material_category: "other",
      oxides: CeramicOxides::KEYS.each_with_object({}) do |ox, h|
        h[ox] = { "TiO2" => 91.0, "Fe2O3" => 6.5, "SiO2" => 1.5, "Al2O3" => 0.5, "LOI" => 0.5 }.fetch(ox, 0.0)
      end.freeze,
      minor_oxides: {}.freeze,
      notes: "Natural titanium-iron oxide concentrate supplying TiO2 for basaltic and clay twin formulations."
    ).freeze

    Result = Struct.new(
      :ingredients,
      :target_anhydrous_oxides,
      :twin_anhydrous_oxides,
      :oxide_residuals,
      :rmsd_wt_pct,
      :max_abs_residual_wt_pct,
      :quality_tier,
      :quality_label,
      :caveat_note,
      :sample_loi_pct,
      :twin_loi_pct,
      :equivalent_batch_mass_per_100g,
      :twin_umf,
      :glazecalc_bundle_json,
      keyword_init: true
    )

    def self.call(oxides_hash, sample_title: "Local Sample")
      new(oxides_hash, sample_title: sample_title).call
    end

    def initialize(oxides_hash, sample_title: "Local Sample")
      @raw_oxides = (oxides_hash.is_a?(Hash) ? oxides_hash : {}).transform_keys(&:to_s)
      @sample_title = sample_title.to_s.strip.presence || "Local Sample"
    end

    def call
      normalized_all = CeramicOxides.normalize(@raw_oxides)
      return nil if normalized_all.nil?

      fired_sum = FIRED_KEYS.sum { |k| [ normalized_all[k].to_f, 0.0 ].max }
      return nil unless fired_sum.positive?

      target_fired = FIRED_KEYS.each_with_object({}) do |k, h|
        h[k] = ([ normalized_all[k].to_f, 0.0 ].max / fired_sum) * 100.0
      end

      materials = basis_materials
      raw_weights = solve_nnls(materials, target_fired)
      total_raw = raw_weights.sum
      return nil unless total_raw.positive?

      # Prune trace ingredients < 0.25% and re-solve cleanly on active support
      active_indices = raw_weights.each_index.select { |j| (raw_weights[j] / total_raw) * 100.0 >= 0.25 }
      active_indices = [ raw_weights.each_with_index.max_by(&:first).last ] if active_indices.empty?
      active_materials = active_indices.map { |j| materials[j] }
      polished_weights = solve_nnls(active_materials, target_fired)
      polished_sum = polished_weights.sum
      return nil unless polished_sum.positive?

      rounded_pcts = polished_weights.map { |w| ((w / polished_sum) * 100.0).round(1) }
      drift = (100.0 - rounded_pcts.sum).round(1)
      if drift.nonzero?
        max_idx = rounded_pcts.each_with_index.max_by(&:first).last
        rounded_pcts[max_idx] = (rounded_pcts[max_idx] + drift).round(1)
      end

      ingredients = active_materials.each_with_index.filter_map do |mat, idx|
        pct = rounded_pcts[idx]
        next unless pct.positive?

        {
          key: mat.key,
          title: mat.title,
          percentage: pct,
          grams_per_100g: pct
        }
      end.sort_by { |item| -item[:percentage] }

      mat_by_key = materials.index_by(&:key)
      twin_raw = CeramicOxides::KEYS.index_with { 0.0 }
      ingredients.each do |ing|
        mat = mat_by_key.fetch(ing[:key])
        frac = ing[:percentage] / 100.0
        CeramicOxides::KEYS.each do |ox|
          twin_raw[ox] += frac * mat.oxides[ox].to_f
        end
      end

      twin_fired_sum = FIRED_KEYS.sum { |ox| twin_raw[ox] }
      twin_fired = FIRED_KEYS.each_with_object({}) do |ox, h|
        h[ox] = twin_fired_sum.positive? ? ((twin_raw[ox] / twin_fired_sum) * 100.0) : 0.0
      end

      residuals = FIRED_KEYS.each_with_object({}) do |ox, h|
        h[ox] = (twin_fired[ox] - target_fired[ox]).round(2)
      end
      sq_err = FIRED_KEYS.sum { |ox| (twin_fired[ox] - target_fired[ox])**2 } / FIRED_KEYS.size.to_f
      rmsd = Math.sqrt(sq_err).round(2)
      max_abs = residuals.values.map(&:abs).max.round(2)

      sample_loi = normalized_all["LOI"].to_f.clamp(0.0, 95.0).round(2)
      twin_loi = twin_raw["LOI"].clamp(0.0, 95.0).round(2)
      equiv_mass = if (100.0 - twin_loi) > 1.0
        (100.0 * ((100.0 - sample_loi) / (100.0 - twin_loi))).round(1)
      else
        100.0
      end

      tier, tier_label, caveat = classify_fit(rmsd, target_fired)
      twin_norm = CeramicOxides.normalize(twin_raw)
      twin_umf = Chemistry::UmfCalculator.call(twin_norm)

      Result.new(
        ingredients: ingredients,
        target_anhydrous_oxides: target_fired.transform_values { |v| v.round(2) },
        twin_anhydrous_oxides: twin_fired.transform_values { |v| v.round(2) },
        oxide_residuals: residuals,
        rmsd_wt_pct: rmsd,
        max_abs_residual_wt_pct: max_abs,
        quality_tier: tier,
        quality_label: tier_label,
        caveat_note: caveat,
        sample_loi_pct: sample_loi,
        twin_loi_pct: twin_loi,
        equivalent_batch_mass_per_100g: equiv_mass,
        twin_umf: twin_umf,
        glazecalc_bundle_json: build_glazecalc_json(ingredients, mat_by_key, rmsd, equiv_mass)
      )
    end

    private

    def basis_materials
      STOCK_BASIS_KEYS.filter_map { |k| Chemistry::StockMaterialsCatalog.find(k) } +
        [ Chemistry::StockMaterialsCatalog.find("rutile") || AUXILIARY_RUTILE ]
    end

    # Projected Gauss-Seidel Non-Negative Least Squares (x >= 0)
    def solve_nnls(materials, target_fired)
      m = FIRED_KEYS.size
      n = materials.size
      weights = FIRED_KEYS.map { |ox| OXIDE_WEIGHTS.fetch(ox, 1.0) }

      a = Array.new(m) do |i|
        ox = FIRED_KEYS[i]
        w = weights[i]
        Array.new(n) { |j| w * materials[j].oxides[ox].to_f }
      end
      b = Array.new(m) { |i| weights[i] * target_fired[FIRED_KEYS[i]].to_f }

      ata = Array.new(n) { Array.new(n, 0.0) }
      atb = Array.new(n, 0.0)
      (0...n).each do |j|
        ridge = materials[j].key == "nepheline_syenite" ? 5.0e-3 : 1.0e-5
        (0...n).each do |k|
          sum = 0.0
          (0...m).each { |i| sum += a[i][j] * a[i][k] }
          ata[j][k] = sum
        end
        ata[j][j] += ridge
        rhs = 0.0
        (0...m).each { |i| rhs += a[i][j] * b[i] }
        atb[j] = rhs
      end

      x = Array.new(n, 0.1)
      500.times do
        max_delta = 0.0
        (0...n).each do |j|
          diag = ata[j][j]
          next unless diag > 1.0e-12

          sigma = 0.0
          (0...n).each { |k| sigma += ata[j][k] * x[k] if k != j }
          updated = [ (atb[j] - sigma) / diag, 0.0 ].max
          delta = (updated - x[j]).abs
          max_delta = delta if delta > max_delta
          x[j] = updated
        end
        break if max_delta < 1.0e-8
      end
      x
    end

    def classify_fit(rmsd, target_fired)
      caveat = if target_fired["P2O5"].to_f >= 1.5 || (target_fired["K2O"].to_f >= 6.0 && target_fired["SiO2"].to_f < 40.0)
        "Contains silica-free K₂CO₃ or Ca₃(PO₄)₂ ash components not carried by insoluble feldspars; add bone ash or pearl ash for exact P₂O₅/K₂O match."
      elsif target_fired["Al2O3"].to_f > 42.0 && (target_fired["SiO2"].to_f / [ target_fired["Al2O3"].to_f, 0.1 ].max) < 1.15
        "Sub-kaolinite high-alumina composition (diaspore/gibbsite bearing); supplement EPK Kaolin with calcined alumina (Al₂O₃) for exact Al₂O₃ match."
      end

      if rmsd <= 0.40
        [ :exact, "Exact Studio Twin (≤0.40 wt% RMSD)", caveat ]
      elsif rmsd <= 1.00
        [ :close, "Close Studio Twin (≤1.00 wt% RMSD)", caveat ]
      else
        [ :approximate, "Approximate Silicate Twin", caveat || "Contains non-feldspathic minor components outside standard 10-staple studio inventory." ]
      end
    end

    def build_glazecalc_json(ingredients, mat_by_key, rmsd, equiv_mass)
      title = "#{@sample_title} (Synthetic Studio Twin)"
      notes = "NNLS Synthetic Studio Twin for #{@sample_title} (10-oxide fired RMSD #{format('%.2f', rmsd)} wt%). Use #{format('%.1f', equiv_mass)} g of this dry twin per 100.0 g of raw field sample to match fired oxide mass."

      serialized_materials = ingredients.filter_map do |ing|
        mat = mat_by_key[ing[:key]]
        next unless mat

        normalized = Exporters::GlazecalcMaterialSerializer.normalize_oxides(mat.oxides, minor_oxides: mat.minor_oxides)
        fired_keys = normalized.keys - [ "LOI" ]
        oxide_analysis = fired_keys.each_with_object({}) do |ox, acc|
          acc[ox] = normalized[ox] if normalized[ox].positive?
        end
        {
          "name" => mat.title,
          "percentmole" => "percent",
          "loi" => normalized["LOI"],
          "analysis" => oxide_analysis,
          "oxideAnalysis" => oxide_analysis,
          "oxides" => normalized
        }
      end

      payload = {
        "format" => Exporters::GlazecalcMaterialSerializer::EXPORT_FORMAT,
        "version" => Exporters::GlazecalcMaterialSerializer::EXPORT_VERSION,
        "exportedAt" => Time.current.utc.iso8601,
        "name" => title,
        "notes" => notes,
        "ingredients" => ingredients.map do |ing|
          { "material" => ing[:title], "amount" => ing[:percentage] }
        end,
        "records" => {
          "materials" => serialized_materials,
          "recipes" => [
            {
              "title" => title,
              "materials" => ingredients.map { |ing| { "name" => ing[:title], "amount" => ing[:percentage] } },
              "notes" => notes,
              "firing" => "high"
            }
          ]
        }
      }
      JSON.generate(payload)
    end
  end
end
