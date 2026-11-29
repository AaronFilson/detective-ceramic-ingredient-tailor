# frozen_string_literal: true

module Chemistry
  # Evaluates pre-normalization whole-rock analytical oxide + LOI totals against
  # standard geochemical laboratory QA/QC closure criteria (Washington, 1917;
  # Rollinson, 1993, Using Geochemical Data: Evaluation, Presentation, Interpretation):
  #   - Accepted whole-rock WD-XRF / fusion-ICP sum: 98.00 – 101.50 wt%
  #   - Marginal advisory window: 97.50 – 98.00 wt% or 101.50 – 101.80 wt%
  #   - Out-of-bounds warning: < 97.50 wt% or > 101.80 wt%
  #
  # Non-blocking by design so incomplete historical CSV rows or anhydrous partial
  # digests still normalize cleanly while recording an explicit QA/QC audit note.
  class AnalyticalQaService
    ACCEPTED_MIN_PCT = 98.0
    ACCEPTED_MAX_PCT = 101.5
    WARNING_LOW_PCT  = 97.5
    WARNING_HIGH_PCT = 101.8

    Result = Struct.new(
      :raw_sum_pct,
      :status,
      :accepted,
      :warning_message,
      :badge_label,
      :badge_classes,
      keyword_init: true
    ) do
      def accepted?
        !!accepted
      end
    end

    def self.call(raw_oxides:, minor_oxides: nil, negative_apparent_loi: nil)
      new(
        raw_oxides: raw_oxides,
        minor_oxides: minor_oxides,
        negative_apparent_loi: negative_apparent_loi
      ).call
    end

    def initialize(raw_oxides:, minor_oxides: nil, negative_apparent_loi: nil)
      @raw_oxides = (raw_oxides.is_a?(Hash) ? raw_oxides : {}).transform_keys(&:to_s)
      @minor_oxides = (minor_oxides.is_a?(Hash) ? minor_oxides : {}).transform_keys(&:to_s)
      @negative_apparent_loi = negative_apparent_loi
    end

    def call
      fired_major = (CeramicOxides::KEYS - [ "LOI" ]).sum { |ox| positive_val(@raw_oxides[ox]) }
      non_volatile_minors = @minor_oxides
        .slice(*Chemistry::UmfCalculator::MINOR_FIRED_OXIDES)
        .values
        .sum { |v| positive_val(v) }
      signed_loi = @negative_apparent_loi.nil? ? positive_val(@raw_oxides["LOI"]) : @negative_apparent_loi.to_f
      raw_sum = (fired_major + non_volatile_minors + signed_loi).round(2)

      status, accepted, warning, badge_label, badge_classes = evaluate_sum(raw_sum, signed_loi)

      Result.new(
        raw_sum_pct: raw_sum,
        status: status,
        accepted: accepted,
        warning_message: warning,
        badge_label: badge_label,
        badge_classes: badge_classes
      )
    end

    private

    def evaluate_sum(raw_sum, signed_loi)
      if raw_sum.between?(ACCEPTED_MIN_PCT, ACCEPTED_MAX_PCT)
        [
          :accepted,
          true,
          nil,
          "QA/QC Pass (#{format('%.2f%%', raw_sum)})",
          "bg-emerald-50 text-emerald-900 border-emerald-200"
        ]
      elsif raw_sum >= WARNING_LOW_PCT && raw_sum < ACCEPTED_MIN_PCT
        [
          :marginal,
          true,
          "Analytical QA/QC note: pre-normalization oxide + LOI total is #{format('%.2f', raw_sum)} wt% (slightly below strict 98.0–101.5 wt% Rollinson 1993 WD-XRF closure window).",
          "Marginal Sum (#{format('%.2f%%', raw_sum)})",
          "bg-amber-50 text-amber-900 border-amber-200"
        ]
      elsif raw_sum > ACCEPTED_MAX_PCT && raw_sum <= WARNING_HIGH_PCT
        [
          :marginal,
          true,
          "Analytical QA/QC note: pre-normalization oxide + LOI total is #{format('%.2f', raw_sum)} wt% (slightly above strict 98.0–101.5 wt% Rollinson 1993 WD-XRF closure window).",
          "Marginal Sum (#{format('%.2f%%', raw_sum)})",
          "bg-amber-50 text-amber-900 border-amber-200"
        ]
      elsif raw_sum < WARNING_LOW_PCT
        loi_hint = signed_loi.zero? ? " (LOI reported as 0.00% — verify whether H₂O⁺/CO₂ ignition loss was omitted)" : ""
        [
          :out_of_bounds_low,
          false,
          "Analytical QA/QC warning (Washington, 1917; Rollinson, 1993): pre-normalization sum is low (#{format('%.2f', raw_sum)} wt% < 97.5 wt%)#{loi_hint}; check for omitted LOI, unmeasured minor components (BaO, SrO, SO₃, F, Li₂O, B₂O₃, ZrO₂), or incomplete refractory mineral digestion.",
          "Low Sum QA/QC (#{format('%.2f%%', raw_sum)})",
          "bg-amber-100 text-amber-950 border-amber-300"
        ]
      else
        [
          :out_of_bounds_high,
          false,
          "Analytical QA/QC warning (Washington, 1917; Rollinson, 1993): pre-normalization sum is high (#{format('%.2f', raw_sum)} wt% > 101.8 wt%); check for Fe₂O₃(T) + FeO double-reporting, uncompensated ferrous iron oxidation mass gain, missing O ≡ F/Cl/S subtraction, or XRF matrix drift.",
          "High Sum QA/QC (#{format('%.2f%%', raw_sum)})",
          "bg-amber-100 text-amber-950 border-amber-300"
        ]
      end
    end

    def positive_val(val)
      num = val.to_f
      num.positive? ? num : 0.0
    end
  end
end
