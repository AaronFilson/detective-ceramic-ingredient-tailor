# frozen_string_literal: true

module Chemistry
  # Simulates water levigation (Stokes' Law gravitational settling: v_s = (ρ_p - ρ_w) g d² / 18µ)
  # on wild clays, silty sediments, and weathered granitic saprolites ("decomposed granite"):
  #   - Coarse Settle (>50 µm, settles in ~60–90 s per 15 cm water column): concentrates free quartz & coarse feldspar sand.
  #   - Fine Suspended Slip (<5 µm decanted suspension): concentrates <2 µm phyllosilicates (kaolinite/illite/smectite)
  #     and colloidal iron hydroxides, raising Al2O3 & plasticity while eliminating quartz-inversion dunting!
  class LevigationSimulatorService
    Result = Struct.new(
      :applicable,
      :raw_free_quartz_pct,
      :levigated_oxides,
      :levigated_umf,
      :coarse_sand_oxides,
      :estimated_fine_yield_pct,
      :settling_time_seconds_per_15cm,
      :sio2_delta_wt_pct,
      :al2o3_delta_wt_pct,
      :studio_protocol,
      keyword_init: true
    )

    def self.call(oxides_hash, material_category: "wild_clay", normative: nil)
      new(oxides_hash, material_category: material_category, normative: normative).call
    end

    def initialize(oxides_hash, material_category: "wild_clay", normative: nil)
      @raw_oxides = (oxides_hash.is_a?(Hash) ? oxides_hash : {}).transform_keys(&:to_s)
      @material_category = material_category.to_s
      @normative = normative
    end

    def call
      return nil if @material_category == "wood_ash"

      norm_ox = CeramicOxides.normalize(@raw_oxides)
      return nil if norm_ox.nil?

      # Applicable to wild_clay, other, or weathered saprolitic rock (LOI >= 2.0%)
      return nil if @material_category == "crushed_rock" && norm_ox["LOI"].to_f < 2.0

      norm = @normative || Chemistry::NormativeMineralogyService.call(norm_ox, material_category: @material_category)
      return nil if norm.nil?

      free_qtz = norm.free_quartz_pct.to_f
      feldspar_pct = norm.total_feldspars_pct.to_f
      clay_pct = norm.total_phyllosilicates_pct.to_f
      return nil if free_qtz < 12.0 && feldspar_pct < 15.0

      # Stokes' Law 90-second decant (d_cut ~ 40 µm at 20 °C over 15 cm column):
      # removes ~72% of free quartz sand and ~55% of coarse feldspar silt while retaining ~92% of <2 µm clay.
      removed_qtz = free_qtz * 0.72
      removed_spar = feldspar_pct * 0.55

      fine_raw = norm_ox.dup
      fine_raw["SiO2"] = [ fine_raw["SiO2"] - removed_qtz - (removed_spar * 0.66), 35.0 ].max
      fine_raw["Al2O3"] = [ fine_raw["Al2O3"] - (removed_spar * 0.19), 5.0 ].max
      fine_raw["Na2O"] = [ fine_raw["Na2O"] - (removed_spar * 0.06), 0.05 ].max
      fine_raw["K2O"] = [ fine_raw["K2O"] - (removed_spar * 0.09), 0.10 ].max

      levigated_ox = CeramicOxides.normalize(fine_raw)
      levigated_umf = Chemistry::UmfCalculator.call(levigated_ox)

      coarse_raw = CeramicOxides::KEYS.index_with { 0.0 }
      coarse_raw["SiO2"] = (removed_qtz + (removed_spar * 0.66) + 4.0)
      coarse_raw["Al2O3"] = (removed_spar * 0.19) + 1.5
      coarse_raw["Na2O"] = (removed_spar * 0.06) + 0.3
      coarse_raw["K2O"] = (removed_spar * 0.09) + 0.4
      coarse_raw["Fe2O3"] = [ norm_ox["Fe2O3"] * 0.25, 0.2 ].max
      coarse_raw["CaO"] = [ norm_ox["CaO"] * 0.35, 0.1 ].max
      coarse_raw["LOI"] = 0.8
      coarse_ox = CeramicOxides.normalize(coarse_raw)

      total_removed = (removed_qtz + removed_spar).clamp(10.0, 82.0)
      fine_yield = (100.0 - total_removed).clamp(18.0, 88.0).round(0)

      Result.new(
        applicable: true,
        raw_free_quartz_pct: free_qtz.round(1),
        levigated_oxides: levigated_ox,
        levigated_umf: levigated_umf,
        coarse_sand_oxides: coarse_ox,
        estimated_fine_yield_pct: fine_yield,
        settling_time_seconds_per_15cm: 90,
        sio2_delta_wt_pct: (levigated_ox["SiO2"] - norm_ox["SiO2"]).round(1),
        al2o3_delta_wt_pct: (levigated_ox["Al2O3"] - norm_ox["Al2O3"]).round(1),
        studio_protocol: build_protocol(clay_pct, free_qtz, fine_yield)
      )
    end

    private

    def build_protocol(clay_pct, free_qtz, fine_yield)
      if clay_pct < 25.0
        "Saprolite / Sandy Silt Split: Blunge 1 kg raw material in 4 L water, settle 90 s per 15 cm depth, syphon top slip (~#{fine_yield}% yield) for plastic clay, and save settled feldspathic sand as petuntse glaze stone or throwing grog."
      else
        "Sandy Clay Beneficiation (~#{free_qtz.round(0)}% normative free quartz): Blunge 1:4 in water, settle 90 s per 15 cm depth to drop >40 µm quartz sand, and syphon suspended slip (~#{fine_yield}% yield) onto plaster bats to boost plasticity and prevent 573 °C cooling dunting."
      end
    end
  end
end
