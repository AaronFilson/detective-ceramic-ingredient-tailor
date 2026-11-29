# frozen_string_literal: true

class AssayResult < ApplicationRecord
  belongs_to :user_sample
  belongs_to :reference_assay, optional: true

  after_destroy :cleanup_orphaned_community_reference_assay

  enum :source_type, {
    spatial_heuristic_estimate: 0,
    verified_lab_xrf: 1,
    verified_lab_icpms: 2
  }

  validates :source_type, presence: true
  validates :confidence_score,
    numericality: { greater_than_or_equal_to: 0, less_than_or_equal_to: 1 },
    allow_nil: true

  STRATEGY_LABELS = {
    "same_unit_polygon" => "Tier 0 · Same Macrostrat Unit Polygon (ST_Covers)",
    "upstream_catchment" => "Tier 0b · Upstream Fluvial Catchment (USGS NLDI)",
    "local_15km" => "Tier 1 · Local 15 km Spheroidal Radius",
    "regional_50km" => "Tier 2 · Regional 50 km Spheroidal Radius",
    "regional_50km_unfiltered" => "Tier 3 · Regional 50 km (All Local Lithologies)",
    "lithology_global" => "Tier 4 · Global Lithology Reference Prior",
    "category_default" => "Tier 5 · Material Category Baseline"
  }.freeze

  def verified_lab?
    verified_lab_xrf? || verified_lab_icpms?
  end

  def matched_assay_ids
    prov = spatial_provenance.is_a?(Hash) ? spatial_provenance : {}
    Array(prov["matched_assay_ids"]).filter_map { |id| id.to_i if id.to_i.positive? }
  end

  def matched_reference_assays(limit: 12)
    ids = matched_assay_ids.first(limit)
    return [] if ids.empty?

    by_id = ReferenceAssay.publicly_visible.where(id: ids).index_by(&:id)
    ids.filter_map { |id| by_id[id] }
  end

  def spatial_strategy_label
    prov = spatial_provenance.is_a?(Hash) ? spatial_provenance : {}
    strat = prov["strategy"].to_s
    return nil if strat.blank?

    STRATEGY_LABELS[strat] || strat.tr("_", " ").titleize
  end

  def raw_analytical_sum_pct
    prov = spatial_provenance.is_a?(Hash) ? spatial_provenance : {}
    val = prov["raw_analytical_sum_pct"]
    val.nil? ? nil : val.to_f.round(2)
  end

  def analytical_sum_qa
    prov = spatial_provenance.is_a?(Hash) ? spatial_provenance : {}
    prov["analytical_sum_qa"].presence
  end

  private

  def cleanup_orphaned_community_reference_assay
    return unless promoted_to_reference? && reference_assay_id.present?
    return if AssayResult.where(reference_assay_id: reference_assay_id).exists?

    ref_assay = ReferenceAssay.find_by(id: reference_assay_id)
    return unless ref_assay&.source.to_s.start_with?("community_verified_")

    ref_assay.destroy!
  end
end
