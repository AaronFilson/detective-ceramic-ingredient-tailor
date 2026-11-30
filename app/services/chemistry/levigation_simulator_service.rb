# frozen_string_literal: true

module Chemistry
  # Simulates water levigation (Stokes' Law gravitational settling: v_s = (ρ_p - ρ_w) g d² / 18µ)
  # on wild clays, silty sediments, and weathered granitic saprolites ("decomposed granite"):
  #   - Coarse Settle (>43 µm / +325 mesh, settles in ~90 s per 15 cm water column at 20 °C):
  #     concentrates free quartz & coarse feldspar sand.
  #   - Fine Decanted Slip (<43 µm silt + <2 µm clay suspension): concentrates phyllosilicates
  #     (kaolinite/illite/smectite) and colloidal iron hydroxides, raising Al2O3 & plasticity
  #     while eliminating coarse quartz-inversion dunting under exact oxide mass conservation.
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

      # Applicable to wild_clay, other, or weathered saprolitic rock (LOI >= 2.0%), excluding high-volatile marls/peats
      return nil if @material_category == "crushed_rock" && norm_ox["LOI"].to_f < 2.0
      return nil if norm_ox["LOI"].to_f >= 25.0 || norm_ox["SiO2"].to_f < 35.0

      norm = @normative || Chemistry::NormativeMineralogyService.call(norm_ox, material_category: @material_category)
      return nil if norm.nil?

      free_qtz = norm.free_quartz_pct.to_f
      feldspar_pct = norm.total_feldspars_pct.to_f
      clay_pct = norm.total_phyllosilicates_pct.to_f
      return nil if free_qtz < 12.0 && feldspar_pct < 15.0

      # Stokes' Law 90-second decant (d_cut ≈ 43 µm / 325 mesh at 20 °C over 15 cm column):
      # removes ~72% of free quartz sand and ~55% of coarse feldspar silt while retaining <2 µm clay.
      # Enforces exact oxide-by-oxide mass conservation: coarse_raw[k] + fine_raw[k] == norm_ox[k].
      removed_qtz = [ free_qtz * 0.72, norm_ox["SiO2"].to_f * 0.78 ].min
      removed_spar = feldspar_pct * 0.55

      coarse_raw = CeramicOxides::KEYS.index_with { 0.0 }
      coarse_raw["SiO2"]  = [ removed_qtz + (removed_spar * 0.66), norm_ox["SiO2"].to_f * 0.85 ].min
      coarse_raw["Al2O3"] = [ removed_spar * 0.19, norm_ox["Al2O3"].to_f * 0.75 ].min
      coarse_raw["Na2O"]  = [ removed_spar * 0.06, norm_ox["Na2O"].to_f * 0.80 ].min
      coarse_raw["K2O"]   = [ removed_spar * 0.09, norm_ox["K2O"].to_f * 0.75 ].min
      coarse_raw["CaO"]   = norm_ox["CaO"].to_f * 0.30
      coarse_raw["Fe2O3"] = norm_ox["Fe2O3"].to_f * 0.18
      coarse_raw["TiO2"]  = norm_ox["TiO2"].to_f * 0.25
      coarse_raw["MgO"]   = norm_ox["MgO"].to_f * 0.15
      coarse_raw["P2O5"]  = norm_ox["P2O5"].to_f * 0.30
      coarse_raw["MnO"]   = norm_ox["MnO"].to_f * 0.20
      coarse_raw["LOI"]   = [ norm_ox["LOI"].to_f * 0.06, 0.8 ].min

      raw_coarse_sum = coarse_raw.values.sum
      return nil unless raw_coarse_sum.positive?

      if raw_coarse_sum > 82.0
        scale = 82.0 / raw_coarse_sum
        coarse_raw.transform_values! { |v| v * scale }
        raw_coarse_sum = 82.0
      elsif raw_coarse_sum < 10.0
        scale = [ 10.0 / raw_coarse_sum, 1.0 ].max
        coarse_raw = coarse_raw.each_with_object({}) { |(k, v), h| h[k] = [ v * scale, norm_ox[k].to_f * 0.85 ].min }
        raw_coarse_sum = coarse_raw.values.sum
      end

      fine_raw = CeramicOxides::KEYS.each_with_object({}) do |k, h|
        h[k] = [ norm_ox[k].to_f - coarse_raw[k].to_f, 0.0 ].max
      end

      levigated_ox = CeramicOxides.normalize(fine_raw)
      levigated_umf = Chemistry::UmfCalculator.call(levigated_ox)
      coarse_ox = CeramicOxides.normalize(coarse_raw)
      fine_yield = (100.0 - raw_coarse_sum).clamp(18.0, 90.0).round(0)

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
