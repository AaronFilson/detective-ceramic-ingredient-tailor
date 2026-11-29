# frozen_string_literal: true

require "openssl"

class ReferenceAssay < ApplicationRecord
  include Geolocatable

  COORDINATE_PRIVACY_MODES = %w[exact fuzzed_2km].freeze
  COMMUNITY_SOURCE_PREFIX = "community_"
  KM_PER_DEGREE_LAT = 111.1949266

  enum :moderation_status, {
    approved: 0,
    flagged: 1,
    hidden: 2
  }, default: :approved

  belongs_to :promoted_by_user, class_name: "User", optional: true
  belongs_to :flagged_by_user, class_name: "User", optional: true
  belongs_to :moderated_by_user, class_name: "User", optional: true

  validates :source, presence: true
  validates :external_id, uniqueness: { scope: :source }, allow_nil: true
  validates :coordinate_privacy, inclusion: { in: COORDINATE_PRIVACY_MODES }

  scope :publicly_visible, -> { where.not(moderation_status: :hidden) }
  scope :community_contributed, -> { where("reference_assays.source LIKE ?", "#{COMMUNITY_SOURCE_PREFIX}%") }
  scope :authoritative_reference, -> { where.not("reference_assays.source LIKE ?", "#{COMMUNITY_SOURCE_PREFIX}%") }
  scope :by_source, ->(source) { where(source: source) }
  scope :by_rock_type, ->(rock_type) { where(rock_type: rock_type) }
  scope :within_polygon, ->(geometry) {
    if geometry.present?
      wkt = geometry.respond_to?(:as_text) ? geometry.as_text : geometry.to_s
      where(
        "reference_assays.location IS NOT NULL AND ST_Covers(ST_GeomFromText(?, 4326), reference_assays.location::geometry)",
        wkt
      )
    else
      none
    end
  }

  def self.fuzz_coordinates(lat, lng, seed_key: nil)
    lat_f = Float(lat)
    lng_f = Float(lng)

    if seed_key.present?
      digest = OpenSSL::HMAC.hexdigest(
        "SHA256",
        "#{Rails.application.secret_key_base}:atlas-coordinate-fuzz:v1",
        seed_key.to_s
      )
      u_dist = digest[0, 8].to_i(16) / 4_294_967_295.0
      u_bearing = digest[8, 8].to_i(16) / 4_294_967_295.0
    else
      u_dist = SecureRandom.random_number
      u_bearing = SecureRandom.random_number
    end

    distance_km = 1.6 + (u_dist * 0.8)
    bearing_rad = u_bearing * 2.0 * Math::PI

    delta_north_km = distance_km * Math.cos(bearing_rad)
    delta_east_km = distance_km * Math.sin(bearing_rad)
    cos_lat = [ Math.cos(lat_f * Math::PI / 180.0).abs, 0.01 ].max
    km_per_deg_lng = KM_PER_DEGREE_LAT * cos_lat

    fuzzed_lat = (lat_f + (delta_north_km / KM_PER_DEGREE_LAT)).clamp(-90.0, 90.0).round(4)
    fuzzed_lng = (lng_f + (delta_east_km / km_per_deg_lng)).clamp(-180.0, 180.0).round(4)

    [ fuzzed_lat, fuzzed_lng ]
  end

  def oxide_value(key)
    val = oxides[key.to_s]
    val.nil? ? nil : val.to_f
  end

  def community_contributed?
    source.to_s.start_with?(COMMUNITY_SOURCE_PREFIX)
  end

  def fuzzed_coordinates?
    coordinate_privacy == "fuzzed_2km"
  end

  def display_title
    meta = raw_metadata.is_a?(Hash) ? raw_metadata : {}
    meta["sample_title"].presence ||
      meta["locality"].presence ||
      meta["LOCALITY"].presence ||
      meta["formation"].presence ||
      meta["FORMATION"].presence ||
      (rock_type.present? ? rock_type.to_s.tr("_", " ").titleize : "Assay ##{id}")
  end
end
