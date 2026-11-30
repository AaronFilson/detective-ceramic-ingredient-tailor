# frozen_string_literal: true

class FieldObservation < ApplicationRecord
  ALLOWED_PHOTO_CONTENT_TYPES = %w[image/jpeg image/png image/webp].freeze
  MAX_PHOTO_BYTE_SIZE = 10.megabytes

  belongs_to :user_sample

  has_one_attached :raw_tile_photo
  has_one_attached :fired_tile_photo

  enum :vinegar_fizz, {
    none: 0,
    slight: 1,
    vigorous: 2
  }, prefix: true

  enum :slaking_behavior, {
    fast_disintegration: 0,
    slow_flake: 1,
    no_slake: 2
  }

  enum :plasticity, {
    short_non_plastic: 0,
    moderate: 1,
    high_plastic: 2
  }

  enum :melt_state, {
    refractory_chalky: 0,
    vitrified_tight: 1,
    bloated: 2,
    melted_fluid: 3
  }

  HCL_POWDER_FIZZ_OPTIONS = %w[
    untested
    none
    cold_intact
    powdered_only
    warm_only
    sulfide_h2s
  ].freeze

  STREAK_COLOR_OPTIONS = %w[
    white_colorless
    cherry_red
    yellow_ochre
    jet_black
    chocolate_brown
    straw_tan
    sooty_bluish_black
    greenish_black_sulfide
    scarlet_orange_toxic
  ].freeze

  CLEAVAGE_HABIT_OPTIONS = %w[
    conchoidal_glassy
    two_90_striated_plag
    two_90_perthitic_kspar
    splintery_spodumene
    basal_sheet_mica
    rhombohedral_carbonate
    octahedral_fluorite
    amphibole_56_124
    fibrous_asbestiform
    massive_granular
  ].freeze

  MAGNET_RESPONSE_OPTIONS = %w[
    none
    weak_paramagnetic
    strong_magnetite
    pyrrhotite_bronze
    beneficiated_stripped
  ].freeze

  UV_FLUORESCENCE_OPTIONS = %w[
    none
    chartreuse_uranyl
    blue_violet_fluorite
    apricot_sodalite
    cherry_red_lithium
    orange_red_calcite
    yellow_orange_wollastonite
    ice_blue_scheelite
  ].freeze

  ROCK_TEXTURE_OPTIONS = %w[
    vitric_glassy
    aphanitic_fine
    phaneritic_coarse
    pegmatitic_giant
    foliated_micaceous
    vesicular_scoria
  ].freeze

  TARGET_MESH_OPTIONS = [ 60, 80, 100, 200, 325 ].freeze

  validates :shrinkage_percent,
    :water_of_plasticity,
    :drying_shrinkage_percent,
    :firing_shrinkage_percent,
    :boiling_water_absorption_percent,
    numericality: { greater_than_or_equal_to: 0, less_than_or_equal_to: 100 },
    allow_nil: true
  validates :mohs_hardness,
    numericality: { greater_than_or_equal_to: 1.0, less_than_or_equal_to: 10.0 },
    allow_nil: true,
    if: -> { has_attribute?(:mohs_hardness) }
  validates :specific_gravity,
    numericality: { greater_than_or_equal_to: 1.0, less_than_or_equal_to: 20.0 },
    allow_nil: true,
    if: -> { has_attribute?(:specific_gravity) }
  validates :hcl_powder_fizz, inclusion: { in: HCL_POWDER_FIZZ_OPTIONS }, allow_blank: true, if: -> { has_attribute?(:hcl_powder_fizz) }
  validates :streak_color, inclusion: { in: STREAK_COLOR_OPTIONS }, allow_blank: true, if: -> { has_attribute?(:streak_color) }
  validates :cleavage_habit, inclusion: { in: CLEAVAGE_HABIT_OPTIONS }, allow_blank: true, if: -> { has_attribute?(:cleavage_habit) }
  validates :magnet_response, inclusion: { in: MAGNET_RESPONSE_OPTIONS }, allow_blank: true, if: -> { has_attribute?(:magnet_response) }
  validates :uv_fluorescence, inclusion: { in: UV_FLUORESCENCE_OPTIONS }, allow_blank: true, if: -> { has_attribute?(:uv_fluorescence) }
  validates :rock_texture, inclusion: { in: ROCK_TEXTURE_OPTIONS }, allow_blank: true, if: -> { has_attribute?(:rock_texture) }
  validates :target_mesh_size, inclusion: { in: TARGET_MESH_OPTIONS }, allow_nil: true, if: -> { has_attribute?(:target_mesh_size) }
  validate :validate_tile_photos

  def has_mineralogy_kit_data?
    %i[
      hcl_powder_fizz mohs_hardness streak_color cleavage_habit
      specific_gravity magnet_response uv_fluorescence rock_texture target_mesh_size
    ].any? do |attr|
      next false unless has_attribute?(attr)

      val = public_send(attr)
      val.present? && val.to_s != "untested" && val.to_s != "none"
    end
  end

  def effective_total_shrinkage
    return shrinkage_percent.to_f if shrinkage_percent.present?
    return nil if drying_shrinkage_percent.blank? && firing_shrinkage_percent.blank?

    d = drying_shrinkage_percent.to_f
    f = firing_shrinkage_percent.to_f
    (d + f - ((d * f) / 100.0)).round(2)
  end

  private

  def validate_tile_photos
    { raw_tile_photo: raw_tile_photo, fired_tile_photo: fired_tile_photo }.each do |attr, attachment|
      next unless attachment.attached?

      blob = attachment.blob
      next unless blob

      unless ALLOWED_PHOTO_CONTENT_TYPES.include?(blob.content_type)
        errors.add(attr, "must be a JPEG, PNG, or WebP image (got #{blob.content_type || 'unknown'})")
      end

      if blob.byte_size.to_i > MAX_PHOTO_BYTE_SIZE
        errors.add(attr, "must be 10 MB or smaller")
      end
    end
  end
end
