# frozen_string_literal: true

module Chemistry
  # Computes publication-standard silicate chemical weathering, provenance maturity,
  # and IUGS Le Bas et al. (1986) Total Alkali-Silica (TAS) igneous classifications
  # from major oxide wt% analyses:
  #   - CIA: Chemical Index of Alteration (Nesbitt & Young, 1982; McLennan, 1993 CaO* cap)
  #   - PIA: Plagioclase Index of Alteration (Fedo et al., 1995)
  #   - ICV: Index of Compositional Variability (Cox et al., 1995)
  #   - WIP: Weathering Index of Parker (Parker, 1970)
  #   - A-CN-K molar ternary coordinates (Al2O3 - [CaO* + Na2O] - K2O)
  #   - IUGS Le Bas et al. (1986) 15-field volatile-free TAS rock classification
  #     with Middlemost (1994) plutonic equivalents & Irvine-Baragar (1971) alkaline divide.
  class WeatheringIndicesService
    Result = Struct.new(
      :cia,
      :pia,
      :icv,
      :wip,
      :a_cn_k,
      :cao_star_moles,
      :carbonate_capped,
      :weathering_regime,
      :ceramic_implication,
      :tas_sio2,
      :tas_alkalis,
      :tas_volcanic_name,
      :tas_plutonic_name,
      :tas_alkaline_series,
      keyword_init: true
    )

    MOLAR_WEIGHTS = CeramicOxides::ALL_OXIDE_MOLAR_WEIGHTS
    CARBONATE_LOI_THRESHOLD = 2.5

    # Upper Continental Crust reference composition (Taylor & McLennan, 1985 / Rudnick & Gao, 2003):
    # A = 52.8%, CN = 35.8%, K = 11.4% (CIA ≈ 52.8)
    UCC_ACNK = { a: 52.8, cn: 35.8, k: 11.4, label: "UCC" }.freeze

    # Official IUGS Le Bas et al. (1986) TAS polygon definitions on 100% volatile-free wt% basis
    # ([SiO2, Na2O + K2O] vertices in counter-clockwise / closed order).
    TAS_FIELDS = [
      {
        code: "F",
        volcanic: "Foidite",
        plutonic: "Foidolite",
        vertices: [ [ 35.0, 0.0 ], [ 41.0, 0.0 ], [ 41.0, 7.0 ], [ 45.0, 9.4 ], [ 48.4, 11.5 ], [ 52.5, 14.0 ], [ 52.5, 18.0 ], [ 35.0, 18.0 ] ].freeze
      },
      {
        code: "Pc",
        volcanic: "Picrobasalt",
        plutonic: "Peridotgabbro",
        vertices: [ [ 41.0, 0.0 ], [ 45.0, 0.0 ], [ 45.0, 3.0 ], [ 41.0, 3.0 ] ].freeze
      },
      {
        code: "U1",
        volcanic: "Tephrite / Basanite",
        plutonic: "Foid Gabbro",
        vertices: [ [ 41.0, 3.0 ], [ 45.0, 3.0 ], [ 45.0, 5.0 ], [ 49.4, 7.3 ], [ 45.0, 9.4 ], [ 41.0, 7.0 ] ].freeze
      },
      {
        code: "U2",
        volcanic: "Phonotephrite",
        plutonic: "Foid Monzodiorite",
        vertices: [ [ 45.0, 9.4 ], [ 49.4, 7.3 ], [ 53.0, 9.3 ], [ 48.4, 11.5 ] ].freeze
      },
      {
        code: "U3",
        volcanic: "Tephriphonolite",
        plutonic: "Foid Monzosyenite",
        vertices: [ [ 48.4, 11.5 ], [ 53.0, 9.3 ], [ 57.6, 11.7 ], [ 52.5, 14.0 ] ].freeze
      },
      {
        code: "Ph",
        volcanic: "Phonolite",
        plutonic: "Foid Syenite",
        vertices: [ [ 52.5, 14.0 ], [ 57.6, 11.7 ], [ 61.0, 13.5 ], [ 63.0, 16.2 ], [ 64.5, 18.0 ], [ 52.5, 18.0 ] ].freeze
      },
      {
        code: "B",
        volcanic: "Basalt",
        plutonic: "Gabbro",
        vertices: [ [ 45.0, 0.0 ], [ 52.0, 0.0 ], [ 52.0, 5.0 ], [ 45.0, 5.0 ] ].freeze
      },
      {
        code: "S1",
        volcanic: "Trachybasalt",
        plutonic: "Monzogabbro",
        vertices: [ [ 45.0, 5.0 ], [ 52.0, 5.0 ], [ 49.4, 7.3 ] ].freeze
      },
      {
        code: "S2",
        volcanic: "Basaltic Trachyandesite",
        plutonic: "Monzodiorite",
        vertices: [ [ 49.4, 7.3 ], [ 52.0, 5.0 ], [ 57.0, 5.9 ], [ 53.0, 9.3 ] ].freeze
      },
      {
        code: "S3",
        volcanic: "Trachyandesite",
        plutonic: "Monzonite",
        vertices: [ [ 53.0, 9.3 ], [ 57.0, 5.9 ], [ 63.0, 7.0 ], [ 57.6, 11.7 ] ].freeze
      },
      {
        code: "T",
        volcanic: "Trachyte / Trachydacite",
        plutonic: "Syenite / Quartz Monzonite",
        vertices: [ [ 57.6, 11.7 ], [ 63.0, 7.0 ], [ 69.0, 8.0 ], [ 69.0, 18.0 ], [ 64.5, 18.0 ], [ 63.0, 16.2 ], [ 61.0, 13.5 ] ].freeze
      },
      {
        code: "O1",
        volcanic: "Basaltic Andesite",
        plutonic: "Gabbroic Diorite",
        vertices: [ [ 52.0, 0.0 ], [ 57.0, 0.0 ], [ 57.0, 5.9 ], [ 52.0, 5.0 ] ].freeze
      },
      {
        code: "O2",
        volcanic: "Andesite",
        plutonic: "Diorite",
        vertices: [ [ 57.0, 0.0 ], [ 63.0, 0.0 ], [ 63.0, 7.0 ], [ 57.0, 5.9 ] ].freeze
      },
      {
        code: "O3",
        volcanic: "Dacite",
        plutonic: "Granodiorite",
        vertices: [ [ 63.0, 0.0 ], [ 77.3, 0.0 ], [ 69.0, 8.0 ], [ 63.0, 7.0 ] ].freeze
      },
      {
        code: "R",
        volcanic: "Rhyolite",
        plutonic: "Granite",
        vertices: [ [ 69.0, 8.0 ], [ 77.3, 0.0 ], [ 85.0, 0.0 ], [ 85.0, 18.0 ], [ 69.0, 18.0 ] ].freeze
      }
    ].freeze

    # Exact published Irvine & Baragar (1971, Can. J. Earth Sci. 8:523–548, Appendix II)
    # 6th-order polynomial giving dividing SiO2 (wt%) as a function of Na2O + K2O (wt%).
    def self.irvine_baragar_sio2(alkalis)
      a = alkalis.to_f.clamp(0.0, 10.5)
      39.0 + (3.9492 * a) - (2.1111 * (a**2)) + (0.86096 * (a**3)) -
        (0.15188 * (a**4)) + (0.01203 * (a**5)) - (0.00033539 * (a**6))
    end

    def self.call(oxides_hash = nil, material_category: nil, **keyword_oxides)
      combined = (oxides_hash.is_a?(Hash) ? oxides_hash : {}).merge(keyword_oxides)
      new(combined, material_category: material_category).call
    end

    def self.tas_applicable?(sample:, assay_result: nil, weathering: nil)
      return false unless sample&.respond_to?(:crushed_rock?) && sample.crushed_rock?

      prov = assay_result&.respond_to?(:spatial_provenance) && assay_result.spatial_provenance.is_a?(Hash) ? assay_result.spatial_provenance : {}
      return false if prov["crm_key"].present? && Chemistry::CertifiedReferenceMaterials.find(prov["crm_key"])&.mineral_separate
      return false if prov["world_benchmark_key"].present? && defined?(Chemistry::WorldCeramicBenchmarks) && Chemistry::WorldCeramicBenchmarks.find(prov["world_benchmark_key"])&.mineral_separate

      ox = (assay_result&.oxides || {}).transform_keys(&:to_s)
      return false if ox["LOI"].to_f >= 2.5

      fired_sum = (CeramicOxides::KEYS - [ "LOI" ]).sum { |k| [ ox[k].to_f, 0.0 ].max }
      return false unless fired_sum.positive?

      al2o3_vf = ([ ox["Al2O3"].to_f, 0.0 ].max / fired_sum) * 100.0
      return false if al2o3_vf > 25.5

      w = weathering || call(ox, material_category: sample.material_category)
      return false if w&.tas_volcanic_name.blank?
      return false if w&.cia && w.cia >= 65.0

      true
    end

    def self.acnk_coordinates(oxides_hash)
      res = call(oxides_hash)
      res&.a_cn_k
    end

    def self.tas_coordinates(oxides_hash)
      res = call(oxides_hash)
      return nil unless res&.tas_sio2

      { sio2: res.tas_sio2, alkalis: res.tas_alkalis, volcanic: res.tas_volcanic_name, plutonic: res.tas_plutonic_name }
    end

    def initialize(oxides_hash, material_category: nil)
      @oxides = (oxides_hash.is_a?(Hash) ? oxides_hash : {}).transform_keys(&:to_s)
      @material_category = material_category&.to_s
    end

    def call
      m_al2o3 = moles("Al2O3")
      m_cao   = moles("CaO")
      m_na2o  = moles("Na2O")
      m_k2o   = moles("K2O")
      m_p2o5  = moles("P2O5")
      m_fe2o3 = moles("Fe2O3")
      m_mgo   = moles("MgO")
      m_mno   = moles("MnO")
      m_tio2  = moles("TiO2")
      loi_wt  = wt("LOI")

      non_silicate = non_silicate_carbonate_or_ash?

      # Apatite stoichiometric CaO subtraction: Ca5(PO4)3(OH) -> 10/3 moles CaO per mole P2O5
      cao_apatite_corr = [ m_cao - ((10.0 / 3.0) * m_p2o5), 0.0 ].max

      # McLennan (1993) silicate CaO* carbonate cap: applied when volatile LOI >= 2.5%
      # (weathered soils/clays/sediments where free calcite occurs), while preserving
      # calcic plagioclase CaO on fresh low-LOI (< 2.5%) igneous rocks (Nesbitt & Young, 1982).
      if non_silicate
        m_cao_star = 0.0
        carbonate_capped = false
      elsif loi_wt >= CARBONATE_LOI_THRESHOLD && cao_apatite_corr > m_na2o
        m_cao_star = m_na2o
        carbonate_capped = wt("CaO") >= 1.0
      else
        m_cao_star = cao_apatite_corr
        carbonate_capped = false
      end

      ultramafic = ultramafic_magnesian_silicate?
      volatile_marl = volatile_marl_or_evaporite?
      skip_acnk = non_silicate || ultramafic || volatile_marl

      acnk_sum = m_al2o3 + m_cao_star + m_na2o + m_k2o
      cia = !skip_acnk && acnk_sum.positive? ? ((m_al2o3 / acnk_sum) * 100.0).round(1) : nil

      al_minus_k = [ m_al2o3 - m_k2o, 0.0 ].max
      pia_denom = al_minus_k + m_cao_star + m_na2o
      pia = !skip_acnk && pia_denom.positive? ? ((al_minus_k / pia_denom) * 100.0).round(1) : nil

      icv_num = m_fe2o3 + m_k2o + m_na2o + m_cao_star + m_mgo + m_mno + m_tio2
      icv = m_al2o3.positive? ? (icv_num / m_al2o3).round(2) : nil

      # Parker (1970) WIP using atomic proportions of mobile cations (2*Na2O, MgO, 2*K2O, CaO*)
      wip = (100.0 * (((2.0 * m_na2o) / 0.35) + (m_mgo / 0.90) + ((2.0 * m_k2o) / 0.25) + (m_cao_star / 0.70))).round(1)

      a_cn_k = if !skip_acnk && acnk_sum.positive?
        a_pct = ((m_al2o3 / acnk_sum) * 100.0).round(2)
        cn_pct = (((m_cao_star + m_na2o) / acnk_sum) * 100.0).round(2)
        k_pct = (100.0 - a_pct - cn_pct).clamp(0.0, 100.0).round(2)
        { a: a_pct, cn: cn_pct, k: k_pct }
      end

      regime, implication = classify_weathering_regime(cia, icv, non_silicate: non_silicate)
      tas_sio2, tas_alk, volcanic, plutonic, alk_series = classify_tas(non_silicate: non_silicate)

      Result.new(
        cia: cia,
        pia: pia,
        icv: icv,
        wip: wip,
        a_cn_k: a_cn_k,
        cao_star_moles: m_cao_star.round(5),
        carbonate_capped: carbonate_capped,
        weathering_regime: regime,
        ceramic_implication: implication,
        tas_sio2: tas_sio2,
        tas_alkalis: tas_alk,
        tas_volcanic_name: volcanic,
        tas_plutonic_name: plutonic,
        tas_alkaline_series: alk_series
      )
    end

    private

    def wt(key)
      val = @oxides[key].to_f
      val.positive? ? val : 0.0
    end

    def moles(key)
      wt(key) / MOLAR_WEIGHTS.fetch(key)
    end

    def non_silicate_carbonate_or_ash?
      sio2_wt = wt("SiO2")
      al2o3_wt = wt("Al2O3")
      ro_wt = wt("CaO") + wt("MgO")
      loi_wt = wt("LOI")

      (sio2_wt < 25.0 && al2o3_wt < 8.0) || (ro_wt >= 25.0 && loi_wt >= 18.0 && sio2_wt < 32.0)
    end

    def ultramafic_magnesian_silicate?
      wt("Al2O3") < 5.0 && (wt("MgO") + wt("Fe2O3")) >= 20.0
    end

    def volatile_marl_or_evaporite?
      wt("LOI") >= 28.0 && !non_silicate_carbonate_or_ash?
    end

    def classify_weathering_regime(cia, icv, non_silicate: false)
      if non_silicate
        return [
          "Carbonate / Non-Silicate Flux System (CIA N/A)",
          "Low-silica carbonate, dolostone, or botanical ash chemistry — acts as an RO/R₂O glaze flux; aluminosilicate CIA/TAS indices do not apply."
        ]
      end

      if volatile_marl_or_evaporite?
        return [
          "Carbonate / Organic-Rich Marlstone (LOI ≥ 28% · CIA N/A)",
          "High-volatile carbonate/kerogen/evaporite sediment — authigenic carbonates and organic loss invalidate aluminosilicate CIA/PIA hydrolysis indices."
        ]
      end

      if ultramafic_magnesian_silicate?
        return [
          "Ultramafic / Magnesian Silicate (Low-Al₂O₃, ICV >> 1)",
          "Mg–Fe silicate assemblage (olivine, serpentine, or talc) — refractory or Mg-matte RO modifier rather than an aluminosilicate clay."
        ]
      end

      return [ "Unclassified", "Insufficient aluminosilicate data." ] if cia.nil?

      if cia < 55.0
        [
          "Unweathered / Feldspathic (CIA < 55)",
          "Fresh primary feldspar/pyroxene rock chemistry — acts as a natural Cone 6–10 glaze flux/melter rather than a plastic clay body."
        ]
      elsif @material_category == "crushed_rock"
        if cia < 65.0
          [
            "Weakly Altered / Peraluminous Rock (CIA 55–65)",
            "Mildly sericitized/kaolinized or peraluminous hard rock — acts as a stoneware/porcelain China Stone flux when milled."
          ]
        elsif cia <= 82.0
          [
            "Hydrothermally Altered Rock · Sericite–Kaolin Zone (CIA 65–82)",
            "Sericitized/kaolinized felsic rock (China Stone / Toseki type) — non-plastic raw rock unless finely milled/levigated for porcelain or celadon."
          ]
        else
          [
            "Intensely Altered / Kaolinized–Silicified Rock (CIA > 82)",
            "Strongly alkali-leached hydrothermal rock — refractory alumina-silica stone requiring added feldspar/lime flux to vitrify."
          ]
        end
      elsif cia < 65.0
        [
          "Incipient Weathering / Rock Flour (CIA 55–65)",
          "Immature glacial/alluvial silt-clay#{icv && icv > 1.0 ? ' (ICV > 1.0)' : ''} — low-to-moderate plasticity and self-fluxing earthenware/slip behavior."
        ]
      elsif cia <= 82.0
        [
          "Moderate Weathering · Illite–Smectite Zone (CIA 65–82)",
          "Balanced 2:1 phyllosilicate stoneware clay maturity — good workability with natural K₂O/Fe₂O₃ vitrification."
        ]
      else
        [
          "Intense Weathering · Kaolinitic Zone (CIA > 82)",
          "Alkali-leached 1:1 kaolin/halloysite residual profile — high Al₂O₃ refractoriness requiring added feldspar/frit to vitrify."
        ]
      end
    end

    def classify_tas(non_silicate: false)
      return [ nil, nil, nil, nil, nil ] if non_silicate

      fired_keys = CeramicOxides::KEYS - [ "LOI" ]
      fired_sum = fired_keys.sum { |k| wt(k) }
      return [ nil, nil, nil, nil, nil ] unless fired_sum.positive?

      scale = 100.0 / fired_sum
      sio2 = (wt("SiO2") * scale).round(2)
      alkalis = ((wt("Na2O") + wt("K2O")) * scale).round(2)
      al2o3_vf = wt("Al2O3") * scale
      return [ nil, nil, nil, nil, nil ] if sio2 < 35.0

      if sio2 > 85.0
        if al2o3_vf < 8.0
          return [ sio2, alkalis, "Ultra-Siliceous / Quartzite–Chert", "Quartzolite (Silexite)", nil ]
        else
          return [ sio2, alkalis, "High-Silica Rhyolite", "Alkali Granite", "Subalkaline" ]
        end
      end

      matched = TAS_FIELDS.find { |f| point_in_polygon?(sio2, alkalis, f[:vertices]) }
      matched ||= nearest_tas_field(sio2, alkalis)

      alk_series = if sio2.between?(39.5, 85.0)
        alkalis >= 10.5 || sio2 < self.class.irvine_baragar_sio2(alkalis) ? "Alkaline" : "Subalkaline"
      end

      [ sio2, alkalis, matched[:volcanic], matched[:plutonic], alk_series ]
    end

    def point_in_polygon?(x, y, vertices)
      inside = false
      n = vertices.length
      j = n - 1
      (0...n).each do |i|
        xi, yi = vertices[i]
        xj, yj = vertices[j]
        on_segment = point_on_segment?(x, y, xi, yi, xj, yj)
        return true if on_segment

        if (yi > y) != (yj > y)
          x_int = ((xj - xi) * (y - yi) / (yj - yi).to_f) + xi
          inside = !inside if x <= x_int
        end
        j = i
      end
      inside
    end

    def point_on_segment?(px, py, x1, y1, x2, y2)
      cross = ((px - x1) * (y2 - y1)) - ((py - y1) * (x2 - x1))
      return false if cross.abs > 1e-6

      px.between?([ x1, x2 ].min - 1e-6, [ x1, x2 ].max + 1e-6) &&
        py.between?([ y1, y2 ].min - 1e-6, [ y1, y2 ].max + 1e-6)
    end

    def nearest_tas_field(sio2, alkalis)
      TAS_FIELDS.min_by do |field|
        cx = field[:vertices].sum(&:first) / field[:vertices].size.to_f
        cy = field[:vertices].sum(&:last) / field[:vertices].size.to_f
        ((sio2 - cx)**2) + ((alkalis - cy)**2)
      end
    end
  end
end
