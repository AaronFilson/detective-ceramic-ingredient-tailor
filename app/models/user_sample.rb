# frozen_string_literal: true

class UserSample < ApplicationRecord
  include Geolocatable

  ALLOWED_PHOTO_CONTENT_TYPES = %w[image/jpeg image/png image/webp].freeze
  MAX_PHOTO_BYTE_SIZE = 10.megabytes

  belongs_to :user, optional: true
  belongs_to :geologic_unit, optional: true
  belongs_to :soil_profile, optional: true

  has_many :field_observations, dependent: :destroy
  has_many :assay_results, dependent: :destroy
  has_many_attached :outcrop_photos

  enum :material_category, {
    wild_clay: 0,
    crushed_rock: 1,
    wood_ash: 2,
    other: 3
  }

  validates :title, presence: true
  validates :material_category, presence: true
  validate :validate_outcrop_photos

  scope :for_owner, ->(user:, guest_token:) {
    if user.present?
      where(user_id: user.id)
    elsif Rails.env.production? || ENV["REQUIRE_API_AUTH"] == "1"
      guest_token.present? ? where(user_id: nil, guest_token: guest_token) : none
    elsif guest_token.present?
      where(user_id: nil, guest_token: [ guest_token, nil ])
    else
      where(user_id: nil, guest_token: nil)
    end
  }

  def self.claim_guest!(guest_token:, user:)
    return 0 if guest_token.blank? || user.blank?

    where(user_id: nil, guest_token: guest_token).update_all(
      user_id: user.id,
      guest_token: nil,
      updated_at: Time.current
    )
  end

  def latest_assay_result
    latest_verified_lab_assay || latest_heuristic_assay_result || newest_record(assay_results)
  end

  def latest_heuristic_assay_result
    if assay_results.loaded?
      assay_results
        .select(&:spatial_heuristic_estimate?)
        .max_by { |ar| [ ar.created_at || Time.at(0), ar.id || 0 ] }
    else
      assay_results.spatial_heuristic_estimate.order(created_at: :desc, id: :desc).first
    end
  end

  def latest_verified_lab_assay
    if assay_results.loaded?
      assay_results
        .select(&:verified_lab?)
        .max_by { |ar| [ ar.created_at || Time.at(0), ar.id || 0 ] }
    else
      assay_results.where(source_type: [ :verified_lab_xrf, :verified_lab_icpms ]).order(created_at: :desc, id: :desc).first
    end
  end

  def latest_field_observation
    newest_record(field_observations)
  end

  def soil_pedology_applicable?
    wild_clay? || other?
  end

  # Resolves carbonate mineral constraints from multi-regime acid tests and pedology:
  # - `hcl_powder_fizz == "none"` rules out both calcite and dolomite.
  # - `hcl_powder_fizz == "powdered_only"` / `"warm_only"` rules out calcite while keeping dolomite (`CaMg(CO3)2`).
  # - Cold 5% acetic vinegar (`vinegar_fizz == "none"`) rules out calcite, while preserving dolomite
  #   when bulk MgO + CaO + LOI indicate a plausible dolomitic marl or dolostone.
  def carbonate_constraints(oxides_hash = nil)
    obs = latest_field_observation
    hcl = obs.respond_to?(:hcl_powder_fizz) ? obs.hcl_powder_fizz.to_s : ""
    cleavage = obs.respond_to?(:cleavage_habit) ? obs.cleavage_habit.to_s : ""
    uv = obs.respond_to?(:uv_fluorescence) ? obs.uv_fluorescence.to_s : ""
    vinegar = obs&.vinegar_fizz.to_s
    soil_hz_caco3 = soil_pedology_applicable? ? soil_profile&.clay_rich_horizon&.dig("caco3_pct") : nil

    return { carbonate_free: false, calcite_free: false, dolomite_free: false } if cleavage == "rhombohedral_carbonate" || uv == "orange_red_calcite"

    case hcl
    when "none"
      { carbonate_free: true, calcite_free: true, dolomite_free: true }
    when "powdered_only", "warm_only"
      { carbonate_free: false, calcite_free: true, dolomite_free: false }
    when "cold_intact"
      { carbonate_free: false, calcite_free: false, dolomite_free: false }
    else
      if vinegar == "none"
        ox = (oxides_hash.is_a?(Hash) ? oxides_hash : latest_assay_result&.oxides || {}).transform_keys(&:to_s)
        n_cao = ox["CaO"].to_f / 56.08
        n_al = ox["Al2O3"].to_f / 101.96
        n_p = ox["P2O5"].to_f / 141.94
        # Stoichiometric excess CaO beyond anorthite + fluorapatite paired with carbonate CO2 LOI
        excess_calcitic = n_cao > (n_al + ((10.0 / 3.0) * n_p) + 0.03) && ox["LOI"].to_f >= 3.5
        dolomite_plausible = ox["MgO"].to_f >= 3.0 && ox["CaO"].to_f >= 3.0 && ox["LOI"].to_f >= 5.0
        if excess_calcitic && !dolomite_plausible
          { carbonate_free: false, calcite_free: false, dolomite_free: false }
        elsif dolomite_plausible
          { carbonate_free: false, calcite_free: true, dolomite_free: false }
        else
          { carbonate_free: true, calcite_free: true, dolomite_free: true }
        end
      elsif vinegar.blank? && !soil_hz_caco3.nil? && soil_hz_caco3.to_f <= 0.0
        { carbonate_free: true, calcite_free: true, dolomite_free: true }
      else
        { carbonate_free: false, calcite_free: false, dolomite_free: false }
      end
    end
  end

  private

  def newest_record(relation)
    if relation.loaded?
      relation.max_by { |rec| [ rec.created_at || Time.at(0), rec.id || 0 ] }
    else
      relation.order(created_at: :desc, id: :desc).first
    end
  end

  def validate_outcrop_photos
    return unless outcrop_photos.attached?

    outcrop_photos.each do |photo|
      blob = photo.blob
      next unless blob

      unless ALLOWED_PHOTO_CONTENT_TYPES.include?(blob.content_type)
        errors.add(:outcrop_photos, "must be a JPEG, PNG, or WebP image (got #{blob.content_type || 'unknown'})")
      end

      if blob.byte_size.to_i > MAX_PHOTO_BYTE_SIZE
        errors.add(:outcrop_photos, "must each be 10 MB or smaller")
      end
    end
  end
end
