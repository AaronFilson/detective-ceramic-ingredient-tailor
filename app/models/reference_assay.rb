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
      rel = where(
        "reference_assays.location IS NOT NULL AND ST_Covers(ST_MakeValid(ST_GeomFromText(?, 4326)), reference_assays.location::geometry)",
        wkt
      )
      if geometry.respond_to?(:envelope) && (env = geometry.envelope) && env.respond_to?(:exterior_ring) && env.exterior_ring
        xs = env.exterior_ring.points.map(&:x)
        ys = env.exterior_ring.points.map(&:y)
        if xs.any? && ys.any?
          c_lat = (ys.min + ys.max) / 2.0
          c_lng = (xs.min + xs.max) / 2.0
          half_lat_km = ((ys.max - ys.min) / 2.0) * KM_PER_DEGREE_LAT
          half_lng_km = ((xs.max - xs.min) / 2.0) * KM_PER_DEGREE_LAT
          bound_meters = ([ Math.hypot(half_lat_km, half_lng_km) * 1.25, 5.0 ].max * 1000.0).round
          rel = rel.within_radius(c_lat, c_lng, bound_meters)
        end
      end
      rel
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

  def igsn
    meta = raw_metadata.is_a?(Hash) ? raw_metadata : {}
    raw = meta["igsn"].presence || meta["IGSN"].presence
    if raw.nil? && %w[earthchem georoc navdat].include?(source.to_s) && external_id.to_s.match?(/\A(?:10\.58052\/)?[A-Z0-9]{9}\z/i)
      raw = external_id.to_s
    end
    return nil if raw.blank?

    cleaned = raw.to_s.strip.sub(/\A(?:https?:\/\/(?:doi\.org|igsn\.org|app\.geosamples\.org\/sample\/igsn)\/|igsn:)/i, "")
    cleaned.match?(/\A(?:10\.58052\/)?[A-Za-z0-9._-]{5,32}\z/) ? cleaned.upcase : nil
  end

  def igsn_url
    code = igsn
    return nil unless code

    handle = code.sub(/\A10\.58052\//, "")
    "https://app.geosamples.org/sample/igsn/#{ERB::Util.url_encode(handle)}"
  end

  def doi
    meta = raw_metadata.is_a?(Hash) ? raw_metadata : {}
    raw = meta["doi"].presence || meta["DOI"].presence || meta["reference_doi"].presence || meta["CITATION_DOI"].presence
    raw = "10.3133/ds801" if raw.blank? && source.to_s == "usgs_ds801"
    return nil if raw.blank?

    cleaned = raw.to_s.strip.sub(/\A(?:https?:\/\/(?:dx\.)?doi\.org\/|doi:\s*)/i, "")
    cleaned.match?(/\A10\.\d{4,9}\/\S+\z/) ? cleaned : nil
  end

  def doi_url
    val = doi
    val ? "https://doi.org/#{val}" : nil
  end

  def citation_text
    meta = raw_metadata.is_a?(Hash) ? raw_metadata : {}
    explicit = meta["citation"].presence || meta["CITATION"].presence || meta["reference"].presence || meta["REFERENCE"].presence
    return explicit.to_s.strip.truncate(160) if explicit.present?

    case source.to_s
    when "usgs_ds801"
      "Smith et al. (2013), USGS Data Series 801"
    when "usgs_ngdb"
      "USGS National Geochemical Database (NGDB)"
    when "foregs_gemas"
      "EuroGeoSurveys FOREGS / GEMAS Geochemical Atlas of Europe"
    when "bgs_uk"
      "British Geological Survey (BGS) Mineral & Geochemical Data (OGL)"
    when "bgr_germany"
      "Bundesanstalt für Geowissenschaften und Rohstoffe (BGR) Germany"
    when "brgm_france"
      "BRGM French Geological Survey Geochemical Reference"
    when "dov_belgium"
      "Databank Ondergrond Vlaanderen (DOV) Belgium"
    when "gba_austria"
      "GeoSphere Austria (GBA) Rohstoffgeologie"
    when "swisstopo_ch"
      "swisstopo Swiss Geological Survey"
    when "cgs_south_africa"
      "Council for Geoscience (CGS) South Africa"
    when "gsi_tellus"
      "Geological Survey Ireland & GSNI Tellus Geochemical Survey (CC-BY 4.0)"
    when "sgu_sweden"
      "Geological Survey of Sweden (SGU) Öppna Data Geochemistry (CC-BY 4.0)"
    when "gtk_finland"
      "Geological Survey of Finland (GTK) Rock & Till Geochemistry (CC-BY 4.0)"
    when "ngu_norway"
      "Geological Survey of Norway (NGU) Industrial Minerals & Bedrock (CC-BY 4.0)"
    when "geus_denmark"
      "Geological Survey of Denmark and Greenland (GEUS) Open Data"
    when "tno_pdok_nl"
      "TNO Geological Survey of the Netherlands / Flanders DOV"
    when "kigam_korea"
      "Korea Institute of Geoscience and Mineral Resources (KIGAM)"
    when "ga_ozchem"
      "Geoscience Australia OZCHEM / NGSA National Geochemical Survey"
    when "gns_petlab"
      "GNS Science New Zealand Petlab Geochemical Database"
    when "gsj_japan"
      "Geological Survey of Japan (AIST) Geochemical Atlas"
    when "nrcan_canada"
      "Natural Resources Canada / Provincial Geological Surveys"
    when "earthchem"
      "EarthChem / PetDB Global Geochemical Synthesis"
    when "intl_ceramic_atlas"
      "Published National Survey & Ceramic Reference Literature"
    end
  end

  def analytical_method_label
    meta = raw_metadata.is_a?(Hash) ? raw_metadata : {}
    raw = (meta["analysis_method"] || meta["analytical_method"] || meta["method"] || meta["METHOD"]).to_s.strip
    if raw.present?
      down = raw.downcase
      return "Handheld ED-pXRF" if down == "pxrf" || down.include?("portable xrf")
      return "WD-XRF" if down == "xrf" || down == "wdxrf" || down == "wd-xrf"
      return "ICP-MS / ICP-AES" if down.match?(/\bicp/)
      return raw.upcase if raw.length <= 10
      return raw.truncate(32)
    end

    case source.to_s
    when "usgs_ds801" then "4-Acid ICP + Rietveld QXRD"
    when "community_verified_icpms" then "Lab ICP-MS"
    when "community_verified_xrf" then "Lab XRF"
    when "usgs_ngdb" then "WD-XRF / ICP"
    end
  end
end
