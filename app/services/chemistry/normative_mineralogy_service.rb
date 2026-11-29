# frozen_string_literal: true

module Chemistry
  # Computes constrained non-negative least-squares (NNLS) normative mineralogy
  # from bulk major-oxide + LOI analyses (Herrmann & Berry, 2002 MINSQ approach):
  #   1. Sedimentary / Weathering Clay Rational Analysis (`:rational_clay`):
  #      Solves over {Quartz, Albite, K-Feldspar, Kaolinite, Illite/Muscovite,
  #      Smectite/Chlorite, Calcite, Dolomite, Hematite/Goethite, Anatase, Apatite}.
  #   2. Igneous Hard-Rock Norm (`:cipw_igneous` for low-LOI `< 3%` `crushed_rock`):
  #      Evaluates mutually exclusive silica-oversaturated (Quartz + Hypersthene)
  #      vs silica-undersaturated (Olivine ± Nepheline, zero Quartz) branches so
  #      Quartz and Olivine never co-exist across the silica-saturation plane.
  class NormativeMineralogyService
    Result = Struct.new(
      :mode,
      :mode_label,
      :minerals,
      :free_quartz_pct,
      :total_phyllosilicates_pct,
      :total_feldspars_pct,
      :total_carbonates_pct,
      :total_mafic_oxides_pct,
      :rmsd_wt_pct,
      :dunting_risk,
      keyword_init: true
    )

    OXIDE_KEYS = CeramicOxides::KEYS
    OXIDE_WEIGHTS = {
      "SiO2"  => 1.0,
      "Al2O3" => 1.4,
      "Fe2O3" => 1.5,
      "CaO"   => 1.8,
      "MgO"   => 1.8,
      "Na2O"  => 2.2,
      "K2O"   => 2.2,
      "TiO2"  => 2.5,
      "P2O5"  => 3.0,
      "MnO"   => 1.0,
      "LOI"   => 1.6
    }.freeze

    CLAY_END_MEMBERS = [
      { key: "quartz",     label: "Quartz (Free SiO₂)", group: :quartz,    oxides: { "SiO2" => 100.0 } },
      { key: "kaolinite",  label: "Kaolinite",          group: :clay,      oxides: { "SiO2" => 46.55, "Al2O3" => 39.50, "LOI" => 13.95 } },
      { key: "illite",     label: "Illite / Muscovite", group: :clay,      oxides: { "SiO2" => 50.40, "Al2O3" => 33.00, "K2O" => 9.80, "MgO" => 1.20, "LOI" => 5.60 } },
      { key: "smectite",   label: "Smectite",           group: :clay,      oxides: { "SiO2" => 54.50, "Al2O3" => 20.00, "Fe2O3" => 3.50, "CaO" => 1.80, "MgO" => 6.20, "Na2O" => 0.50, "LOI" => 13.50 } },
      { key: "chlorite",   label: "Chlorite",           group: :clay,      oxides: { "SiO2" => 28.50, "Al2O3" => 19.50, "Fe2O3" => 18.00, "MgO" => 22.00, "LOI" => 12.00 } },
      { key: "albite",     label: "Albite (Na-Plag)",   group: :feldspar,  oxides: { "SiO2" => 68.74, "Al2O3" => 19.44, "Na2O" => 11.82 } },
      { key: "k_feldspar", label: "K-Feldspar",         group: :feldspar,  oxides: { "SiO2" => 64.76, "Al2O3" => 18.32, "K2O" => 16.92 } },
      { key: "anorthite",  label: "Anorthite (Ca-Plag)", group: :feldspar, oxides: { "SiO2" => 43.19, "Al2O3" => 36.65, "CaO" => 20.16 } },
      { key: "calcite",    label: "Calcite",            group: :carbonate, oxides: { "CaO" => 56.03, "LOI" => 43.97 } },
      { key: "dolomite",   label: "Dolomite",           group: :carbonate, oxides: { "CaO" => 30.41, "MgO" => 21.86, "LOI" => 47.73 } },
      { key: "hematite",   label: "Hematite / Goethite", group: :oxide,    oxides: { "Fe2O3" => 92.00, "MnO" => 1.00, "LOI" => 7.00 } },
      { key: "anatase",    label: "Anatase / Rutile",   group: :oxide,     oxides: { "TiO2" => 100.0 } },
      { key: "apatite",    label: "Apatite",            group: :accessory, oxides: { "CaO" => 55.60, "P2O5" => 42.40, "LOI" => 2.00 } }
    ].freeze

    # Base CIPW-compatible igneous minerals shared across saturation branches.
    # Ilmenite (FeTiO3) expressed on total-iron Fe2O3(T) basis: 79.87 g TiO2 : 79.845 g (0.5 Fe2O3) -> 50.01% TiO2, 49.99% Fe2O3(T).
    IGNEOUS_BASE_MEMBERS = [
      { key: "orthoclase", label: "Orthoclase (Or)",   group: :feldspar,  oxides: { "SiO2" => 64.76, "Al2O3" => 18.32, "K2O" => 16.92 } },
      { key: "albite",     label: "Albite (Ab)",       group: :feldspar,  oxides: { "SiO2" => 68.74, "Al2O3" => 19.44, "Na2O" => 11.82 } },
      { key: "anorthite",  label: "Anorthite (An)",    group: :feldspar,  oxides: { "SiO2" => 43.19, "Al2O3" => 36.65, "CaO" => 20.16 } },
      { key: "diopside",   label: "Diopside (Cpx)",    group: :mafic,     oxides: { "SiO2" => 55.49, "CaO" => 25.90, "MgO" => 18.61 } },
      { key: "magnetite",  label: "Magnetite / Hem.",  group: :oxide,     oxides: { "Fe2O3" => 98.50, "MnO" => 1.50 } },
      { key: "ilmenite",   label: "Ilmenite (Ilm)",    group: :oxide,     oxides: { "TiO2" => 50.01, "Fe2O3" => 49.99 } },
      { key: "apatite",    label: "Apatite (Ap)",      group: :accessory, oxides: { "CaO" => 55.60, "P2O5" => 42.40, "LOI" => 2.00 } },
      { key: "calcite",    label: "Calcite (Cc)",      group: :carbonate, oxides: { "CaO" => 56.03, "LOI" => 43.97 } }
    ].freeze

    HYPERSTHENE_MEMBER = { key: "hypersthene", label: "Hypersthene (Opx)", group: :mafic, oxides: { "SiO2" => 52.00, "Fe2O3" => 24.00, "MgO" => 24.00 } }.freeze
    OLIVINE_MEMBER     = { key: "olivine",     label: "Olivine (Ol)",      group: :mafic, oxides: { "SiO2" => 38.50, "Fe2O3" => 21.50, "MgO" => 40.00 } }.freeze
    NEPHELINE_MEMBER   = { key: "nepheline",   label: "Nepheline (Ne)",    group: :feldspar, oxides: { "SiO2" => 42.30, "Al2O3" => 35.90, "Na2O" => 21.80 } }.freeze
    QUARTZ_MEMBER      = { key: "quartz",      label: "Quartz (Q)",        group: :quartz, oxides: { "SiO2" => 100.0 } }.freeze
    CORUNDUM_MEMBER    = { key: "corundum",    label: "Corundum (C)",      group: :oxide, oxides: { "Al2O3" => 100.0 } }.freeze

    # Three mutually phase-compatible CIPW branches (Cross et al., 1902):
    #   1. Oversaturated: Quartz + Hypersthene + Corundum (no Olivine, no Nepheline)
    #   2. Olivine-hypersthene saturated: Hypersthene + Olivine (no Quartz, no Nepheline)
    #   3. Strongly silica-undersaturated: Olivine + Nepheline (no Quartz, no Hypersthene)
    IGNEOUS_OVERSATURATED     = ([ QUARTZ_MEMBER ] + IGNEOUS_BASE_MEMBERS + [ HYPERSTHENE_MEMBER, CORUNDUM_MEMBER ]).freeze
    IGNEOUS_OLIVINE_SATURATED = (IGNEOUS_BASE_MEMBERS + [ HYPERSTHENE_MEMBER, OLIVINE_MEMBER ]).freeze
    IGNEOUS_UNDERSATURATED    = (IGNEOUS_BASE_MEMBERS + [ OLIVINE_MEMBER, NEPHELINE_MEMBER ]).freeze

    def self.call(oxides_hash, material_category: "wild_clay", carbonate_free: false, calcite_free: false, dolomite_free: false)
      new(
        oxides_hash,
        material_category: material_category,
        carbonate_free: carbonate_free,
        calcite_free: calcite_free,
        dolomite_free: dolomite_free
      ).call
    end

    def initialize(oxides_hash, material_category: "wild_clay", carbonate_free: false, calcite_free: false, dolomite_free: false)
      @raw_oxides = (oxides_hash.is_a?(Hash) ? oxides_hash : {}).transform_keys(&:to_s)
      @material_category = material_category.to_s
      @carbonate_free = !!carbonate_free
      @calcite_free = @carbonate_free || !!calcite_free
      @dolomite_free = @carbonate_free || !!dolomite_free
    end

    def call
      normalized = CeramicOxides.normalize(@raw_oxides)
      return nil if normalized.nil?

      loi = normalized["LOI"].to_f
      is_igneous = @material_category == "crushed_rock" && loi < 3.0 && normalized["SiO2"].to_f >= 35.0

      if is_igneous
        filter_ig = lambda do |list|
          @calcite_free ? list.reject { |m| m[:key] == "calcite" } : list
        end
        branches = [
          solve_assemblage(normalized, filter_ig.call(IGNEOUS_OVERSATURATED)),
          solve_assemblage(normalized, filter_ig.call(IGNEOUS_OLIVINE_SATURATED)),
          solve_assemblage(normalized, filter_ig.call(IGNEOUS_UNDERSATURATED))
        ]
        min_rmsd = branches.map { |b| b[:rmsd] }.min
        chosen = branches.find { |b| b[:rmsd] <= min_rmsd + 0.005 } || branches.first
        mode = :cipw_igneous
        mode_label = "CIPW-Style Igneous Norm (Anhydrous Hard-Rock)"
      else
        clay_members = CLAY_END_MEMBERS.reject do |m|
          (@carbonate_free && m[:group] == :carbonate) ||
            (@calcite_free && m[:key] == "calcite") ||
            (@dolomite_free && m[:key] == "dolomite")
        end
        chosen = solve_assemblage(normalized, clay_members)
        mode = :rational_clay
        mode_label = "Rational Mineralogy (MINSQ Clay / Sediment Basis)"
      end

      build_result(mode, mode_label, chosen)
    end

    private

    # Projected Gauss-Seidel / Coordinate-Descent Non-Negative Least Squares (NNLS):
    # Minimizes ||W (A x - b)||_2^2 + lambda ||x||_2^2 subject to x >= 0.
    def solve_assemblage(target_oxides, members)
      m = OXIDE_KEYS.length
      n = members.length
      w_vec = OXIDE_KEYS.map { |ox| OXIDE_WEIGHTS.fetch(ox, 1.0) }
      b = OXIDE_KEYS.each_with_index.map { |ox, i| target_oxides[ox].to_f * w_vec[i] }

      # Matrix A (m x n) where A[i][j] = wt% of oxide i in 1.0 fraction of mineral j, weighted by w_vec[i]
      a_mat = Array.new(m) { |i| Array.new(n) { |j| members[j][:oxides].fetch(OXIDE_KEYS[i], 0.0) * w_vec[i] } }

      # Precompute Gram matrix G = A^T A + ridge*I and c = A^T b
      ridge = 1e-4
      g_mat = Array.new(n) do |j|
        Array.new(n) do |k|
          dot = (0...m).sum { |i| a_mat[i][j] * a_mat[i][k] }
          j == k ? dot + ridge : dot
        end
      end
      c_vec = Array.new(n) { |j| (0...m).sum { |i| a_mat[i][j] * b[i] } }

      x = Array.new(n, 0.0)
      250.times do
        max_delta = 0.0
        (0...n).each do |j|
          diag = g_mat[j][j]
          next unless diag.positive?

          grad = c_vec[j] - (0...n).sum { |k| g_mat[j][k] * x[k] }
          new_xj = [ x[j] + (grad / diag), 0.0 ].max
          delta = (new_xj - x[j]).abs
          max_delta = delta if delta > max_delta
          x[j] = new_xj
        end
        break if max_delta < 1e-7
      end

      # Compute unweighted oxide RMSD (wt%)
      sq_err = OXIDE_KEYS.sum do |ox|
        pred = (0...n).sum { |j| x[j] * members[j][:oxides].fetch(ox, 0.0) }
        diff = pred - target_oxides[ox].to_f
        diff * diff
      end
      rmsd = Math.sqrt(sq_err / OXIDE_KEYS.length.to_f)

      total_x = x.sum
      pct_weights = total_x.positive? ? x.map { |v| (v / total_x) * 100.0 } : Array.new(n, 0.0)

      { members: members, pct_weights: pct_weights, rmsd: rmsd }
    end

    def build_result(mode, mode_label, fit)
      entries = []
      group_sums = Hash.new(0.0)

      fit[:members].each_with_index do |member, idx|
        pct = fit[:pct_weights][idx].round(1)
        group_sums[member[:group]] += fit[:pct_weights][idx]
        next if pct < 0.5

        entries << {
          key: member[:key],
          label: member[:label],
          group: member[:group],
          percent: pct
        }
      end
      entries.sort_by! { |e| -e[:percent] }

      qtz = group_sums[:quartz].round(1)
      dunting = if qtz >= 40.0
        :high
      elsif qtz >= 25.0
        :moderate
      else
        :low
      end

      Result.new(
        mode: mode,
        mode_label: mode_label,
        minerals: entries,
        free_quartz_pct: qtz,
        total_phyllosilicates_pct: group_sums[:clay].round(1),
        total_feldspars_pct: group_sums[:feldspar].round(1),
        total_carbonates_pct: group_sums[:carbonate].round(1),
        total_mafic_oxides_pct: (group_sums[:mafic] + group_sums[:oxide]).round(1),
        rmsd_wt_pct: fit[:rmsd].round(2),
        dunting_risk: dunting
      )
    end
  end
end
