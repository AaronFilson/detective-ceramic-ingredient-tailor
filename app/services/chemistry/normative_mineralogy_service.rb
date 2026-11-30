# frozen_string_literal: true

module Chemistry
  # Computes box-constrained non-negative least-squares (NNLS) normative mineralogy
  # from bulk major-oxide + LOI (+ optional Li2O) analyses (Herrmann & Berry, 2002 MINSQ;
  # Cross et al., 1902 CIPW thermodynamic phase rules):
  #   1. Sedimentary / Weathering Clay & Hydrothermally Altered China Stone (`:rational_clay`):
  #      Solves over {Quartz, Albite, K-Feldspar, Anorthite, Kaolinite, Illite/Muscovite,
  #      Smectite, Chlorite, Calcite, Dolomite, Hematite/Goethite, Anatase, Apatite} with
  #      exact stoichiometric CaO/MgO/P2O5/TiO2 upper bounds so low-CaO halloysites/kaolins
  #      never fabricate normative Dolomite or Calcite from excess H2O+/organic LOI.
  #   2. Igneous Hard-Rock Norm (`:cipw_igneous` for fresh low-LOI `crushed_rock`):
  #      Enforces both the silica-saturation boundary (Quartz vs Olivine vs Nepheline) AND
  #      the ASI = 1.0 alumina-saturation boundary (Corundum vs Diopside never co-exist),
  #      with independent Enstatite (MgSiO3) + Ferrosilite (FeSiO3) orthopyroxene end-members.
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
      "LOI"   => 1.6,
      "Li2O"  => 3.0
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
    # Ilmenite (FeTiO3) expressed on total-iron Fe2O3(T) basis: 50.01% TiO2, 49.99% Fe2O3(T).
    IGNEOUS_FELDSPAR_OXIDE_MEMBERS = [
      { key: "orthoclase", label: "Orthoclase (Or)",   group: :feldspar,  oxides: { "SiO2" => 64.76, "Al2O3" => 18.32, "K2O" => 16.92 } },
      { key: "albite",     label: "Albite (Ab)",       group: :feldspar,  oxides: { "SiO2" => 68.74, "Al2O3" => 19.44, "Na2O" => 11.82 } },
      { key: "anorthite",  label: "Anorthite (An)",    group: :feldspar,  oxides: { "SiO2" => 43.19, "Al2O3" => 36.65, "CaO" => 20.16 } },
      { key: "magnetite",  label: "Magnetite / Hem.",  group: :oxide,     oxides: { "Fe2O3" => 98.50, "MnO" => 1.50 } },
      { key: "ilmenite",   label: "Ilmenite (Ilm)",    group: :oxide,     oxides: { "TiO2" => 50.01, "Fe2O3" => 49.99 } },
      { key: "apatite",    label: "Apatite (Ap)",      group: :accessory, oxides: { "CaO" => 55.60, "P2O5" => 42.40, "LOI" => 2.00 } }
    ].freeze

    DIOPSIDE_MEMBER    = { key: "diopside",    label: "Diopside (Cpx)",    group: :mafic,     oxides: { "SiO2" => 55.49, "CaO" => 25.90, "MgO" => 18.61 } }.freeze
    ENSTATITE_MEMBER   = { key: "enstatite",   label: "Hypersthene (Opx)", group: :mafic,     oxides: { "SiO2" => 59.85, "MgO" => 40.15 } }.freeze
    FERROSILITE_MEMBER = { key: "ferrosilite", label: "Hypersthene (Opx)", group: :mafic,     oxides: { "SiO2" => 42.94, "Fe2O3" => 56.06, "MnO" => 1.00 } }.freeze
    FORSTERITE_MEMBER  = { key: "forsterite",  label: "Olivine (Ol)",      group: :mafic,     oxides: { "SiO2" => 42.71, "MgO" => 57.29 } }.freeze
    FAYALITE_MEMBER    = { key: "fayalite",    label: "Olivine (Ol)",      group: :mafic,     oxides: { "SiO2" => 27.34, "Fe2O3" => 71.66, "MnO" => 1.00 } }.freeze
    NEPHELINE_MEMBER   = { key: "nepheline",   label: "Nepheline (Ne)",    group: :feldspar,  oxides: { "SiO2" => 42.30, "Al2O3" => 35.90, "Na2O" => 21.80 } }.freeze
    QUARTZ_MEMBER      = { key: "quartz",      label: "Quartz (Q)",        group: :quartz,    oxides: { "SiO2" => 100.0 } }.freeze
    CORUNDUM_MEMBER    = { key: "corundum",    label: "Corundum (C)",      group: :oxide,     oxides: { "Al2O3" => 100.0 } }.freeze
    CALCITE_IG_MEMBER  = { key: "calcite",     label: "Calcite (Cc)",      group: :carbonate, oxides: { "CaO" => 56.03, "LOI" => 43.97 } }.freeze
    SPODUMENE_MEMBER   = { key: "spodumene",   label: "Spodumene (Spd)",   group: :feldspar,  oxides: { "SiO2" => 64.57, "Al2O3" => 27.40, "Li2O" => 8.03 } }.freeze
    VOLATILE_SLACK     = { key: "volatile_slack", label: "Adsorbed H₂O / Organic", group: :volatile, oxides: { "LOI" => 100.0 }, extra_ridge: 250.0 }.freeze

    def self.call(oxides_hash, material_category: "wild_clay", minor_oxides: nil, carbonate_free: false, calcite_free: false, dolomite_free: false)
      new(
        oxides_hash,
        material_category: material_category,
        minor_oxides: minor_oxides,
        carbonate_free: carbonate_free,
        calcite_free: calcite_free,
        dolomite_free: dolomite_free
      ).call
    end

    def initialize(oxides_hash, material_category: "wild_clay", minor_oxides: nil, carbonate_free: false, calcite_free: false, dolomite_free: false)
      @raw_oxides = (oxides_hash.is_a?(Hash) ? oxides_hash : {}).transform_keys(&:to_s)
      @minor_oxides = (minor_oxides.is_a?(Hash) ? minor_oxides : {}).transform_keys(&:to_s)
      @material_category = material_category.to_s
      @carbonate_free = !!carbonate_free
      @calcite_free = @carbonate_free || !!calcite_free
      @dolomite_free = @carbonate_free || !!dolomite_free
    end

    def call
      li2o_raw = [ @minor_oxides["Li2O"].to_f, @raw_oxides["Li2O"].to_f ].max
      has_li2o = li2o_raw >= 0.20

      normalized = CeramicOxides.normalize(@raw_oxides)
      return nil if normalized.nil?

      active_oxide_keys = has_li2o ? (OXIDE_KEYS + [ "Li2O" ]) : OXIDE_KEYS
      if has_li2o
        total_with_li = @raw_oxides.slice(*OXIDE_KEYS).values.sum { |v| [ v.to_f, 0.0 ].max } + li2o_raw
        scale = total_with_li.positive? ? (100.0 / total_with_li) : 1.0
        normalized = OXIDE_KEYS.each_with_object({}) { |k, h| h[k] = ([ @raw_oxides[k].to_f, 0.0 ].max * scale).round(4) }
        normalized["Li2O"] = (li2o_raw * scale).round(4)
      end

      loi = normalized["LOI"].to_f
      asi = compute_alumina_saturation_index(normalized)

      # Hydrothermally altered peraluminous rocks (Cornwall Stone LOI 1.72% ASI 1.15,
      # Tirschenreuth China Stone LOI 2.78%, Arita Toseki LOI 3.10%) carry kaolinite + sericite,
      # not anhydrous CIPW corundum + calcite.
      hydrothermally_altered_rock = @material_category == "crushed_rock" && loi >= 1.4 && asi >= 1.12
      is_igneous = @material_category == "crushed_rock" && loi < 3.0 && !hydrothermally_altered_rock && normalized["SiO2"].to_f >= 35.0

      if is_igneous
        chosen = solve_cipw_branches(normalized, active_oxide_keys, asi: asi, has_li2o: has_li2o)
        mode = :cipw_igneous
        mode_label = "CIPW-Style Igneous Norm (Anhydrous Hard-Rock)"
      else
        exclude_rock_carbonates = @material_category == "crushed_rock" && (loi < 3.5 || normalized["CaO"].to_f < 2.5)
        clay_members = CLAY_END_MEMBERS.reject do |m|
          ((@carbonate_free || exclude_rock_carbonates) && m[:group] == :carbonate) ||
            (@calcite_free && m[:key] == "calcite") ||
            (@dolomite_free && m[:key] == "dolomite")
        end
        clay_members += [ SPODUMENE_MEMBER ] if has_li2o
        clay_members += [ VOLATILE_SLACK ] if loi.positive?

        chosen = solve_assemblage(normalized, clay_members, active_oxide_keys)
        mode = :rational_clay
        mode_label = if hydrothermally_altered_rock
          "Rational Mineralogy (Hydrothermally Altered China Stone / Toseki)"
        else
          "Rational Mineralogy (MINSQ Clay / Sediment Basis)"
        end
      end

      build_result(mode, mode_label, chosen)
    end

    private

    def compute_alumina_saturation_index(ox)
      m_al = ox["Al2O3"].to_f / 101.96
      m_ca_sil = [ (ox["CaO"].to_f / 56.08) - ((10.0 / 3.0) * (ox["P2O5"].to_f / 141.94)), 0.0 ].max
      m_na = ox["Na2O"].to_f / 61.98
      m_k  = ox["K2O"].to_f / 94.20
      m_li = ox["Li2O"].to_f / 29.88
      denom = m_ca_sil + m_na + m_k + m_li
      denom.positive? ? (m_al / denom) : 2.0
    end

    def solve_cipw_branches(normalized, active_oxide_keys, asi:, has_li2o:)
      peraluminous = asi > 1.015
      base = IGNEOUS_FELDSPAR_OXIDE_MEMBERS.dup
      base << (peraluminous ? CORUNDUM_MEMBER : DIOPSIDE_MEMBER)
      base << SPODUMENE_MEMBER if has_li2o
      if !@calcite_free && normalized["CaO"].to_f >= 2.5 && normalized["LOI"].to_f >= 1.5
        base << CALCITE_IG_MEMBER
      elsif normalized["LOI"].to_f.positive?
        base << VOLATILE_SLACK
      end

      opx = [ ENSTATITE_MEMBER, FERROSILITE_MEMBER ]
      ol  = [ FORSTERITE_MEMBER, FAYALITE_MEMBER ]
      branches = [
        solve_assemblage(normalized, [ QUARTZ_MEMBER ] + base + opx, active_oxide_keys),
        solve_assemblage(normalized, base + opx + ol, active_oxide_keys),
        solve_assemblage(normalized, base + ol + [ NEPHELINE_MEMBER ], active_oxide_keys)
      ]
      min_rmsd = branches.map { |b| b[:rmsd] }.min
      branches.find { |b| b[:rmsd] <= min_rmsd + 0.005 } || branches.first
    end

    def stoichiometric_upper_bound(member, target_oxides)
      case member[:key]
      when "calcite"
        [
          target_oxides["CaO"].to_f / 56.03,
          (target_oxides["LOI"].to_f + 1.0) / 43.97
        ].min
      when "dolomite"
        [
          target_oxides["CaO"].to_f / 30.41,
          target_oxides["MgO"].to_f / 21.86,
          (target_oxides["LOI"].to_f + 1.0) / 47.73
        ].min
      when "magnetite"
        # Middlemost (1989, Earth-Sci. Rev. 27:215-224) volcanic ferric/total-iron ratio
        # prevents XRF Fe2O3(T) collinearity from collapsing Ferrosilite (Opx) into Quartz + Magnetite:
        # Magnetite (FeO·Fe2O3) uses 2/3 Fe3+ + 1/3 Fe2+, so wt_max(Mt) ≈ 1.5 * f_Fe3+ * Fe2O3(T).
        anhydrous_sio2 = target_oxides["SiO2"].to_f / [ 1.0 - (target_oxides["LOI"].to_f / 100.0), 0.1 ].max
        f_fe3 = if anhydrous_sio2 < 52.0
          0.16
        elsif anhydrous_sio2 < 57.0
          0.21
        elsif anhydrous_sio2 < 63.0
          0.25
        else
          0.33
        end
        (1.5 * f_fe3 * target_oxides["Fe2O3"].to_f) / 98.50
      when "apatite"
        target_oxides["P2O5"].to_f / 42.40
      when "anatase"
        target_oxides["TiO2"].to_f / 100.0
      when "ilmenite"
        target_oxides["TiO2"].to_f / 50.01
      when "spodumene"
        target_oxides["Li2O"].to_f / 8.03
      when "volatile_slack"
        target_oxides["LOI"].to_f / 100.0
      else
        1.5
      end
    end

    # Box-Constrained Coordinate-Descent Non-Negative Least Squares (NNLS):
    # Minimizes ||W (A x - b)||_2^2 + lambda ||x||_2^2 subject to 0 <= x_j <= u_j.
    def solve_assemblage(target_oxides, members, active_oxide_keys)
      m = active_oxide_keys.length
      n = members.length
      w_vec = active_oxide_keys.map { |ox| OXIDE_WEIGHTS.fetch(ox, 1.0) }
      b = active_oxide_keys.each_with_index.map { |ox, i| target_oxides[ox].to_f * w_vec[i] }
      u_bounds = members.map { |mem| stoichiometric_upper_bound(mem, target_oxides) }

      a_mat = Array.new(m) { |i| Array.new(n) { |j| members[j][:oxides].fetch(active_oxide_keys[i], 0.0) * w_vec[i] } }

      base_ridge = 1e-4
      g_mat = Array.new(n) do |j|
        extra_r = members[j][:extra_ridge].to_f
        Array.new(n) do |k|
          dot = (0...m).sum { |i| a_mat[i][j] * a_mat[i][k] }
          j == k ? dot + base_ridge + extra_r : dot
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
          new_xj = (x[j] + (grad / diag)).clamp(0.0, u_bounds[j])
          delta = (new_xj - x[j]).abs
          max_delta = delta if delta > max_delta
          x[j] = new_xj
        end
        break if max_delta < 1e-7
      end

      sq_err = OXIDE_KEYS.sum do |ox|
        pred = (0...n).sum { |j| x[j] * members[j][:oxides].fetch(ox, 0.0) }
        diff = pred - target_oxides[ox].to_f
        diff * diff
      end
      rmsd = Math.sqrt(sq_err / OXIDE_KEYS.length.to_f)

      solid_total = (0...n).sum { |j| members[j][:group] == :volatile ? 0.0 : x[j] }
      pct_weights = Array.new(n) do |j|
        if members[j][:group] == :volatile || !solid_total.positive?
          0.0
        else
          (x[j] / solid_total) * 100.0
        end
      end

      { members: members, pct_weights: pct_weights, rmsd: rmsd }
    end

    def build_result(mode, mode_label, fit)
      entries_by_key = {}
      group_sums = Hash.new(0.0)

      fit[:members].each_with_index do |member, idx|
        next if member[:group] == :volatile

        wt = fit[:pct_weights][idx]
        group_sums[member[:group]] += wt
        canon_key, canon_label = if %w[enstatite ferrosilite].include?(member[:key])
          [ "hypersthene", "Hypersthene (Opx)" ]
        elsif %w[forsterite fayalite].include?(member[:key])
          [ "olivine", "Olivine (Ol)" ]
        else
          [ member[:key], member[:label] ]
        end

        if entries_by_key[canon_key]
          entries_by_key[canon_key][:raw_wt] += wt
        else
          entries_by_key[canon_key] = {
            key: canon_key,
            label: canon_label,
            group: member[:group],
            raw_wt: wt
          }
        end
      end

      entries = entries_by_key.values.filter_map do |item|
        pct = item[:raw_wt].round(1)
        next if pct < 0.5

        { key: item[:key], label: item[:label], group: item[:group], percent: pct }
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
