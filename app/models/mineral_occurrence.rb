# frozen_string_literal: true

class MineralOccurrence < ApplicationRecord
  include Geolocatable

  CERAMIC_COMMODITIES = %w[
    feldspar lithium spodumene petalite lepidolite talc soapstone
    wollastonite kaolin clay bentonite silica quartz quartzite
    dolomite limestone magnesite olivine basalt andesite rhyolite
    granite pegmatite pumice borax colemanite boron barite
    strontium celestite apatite zircon rutile ilmenite iron
    hematite magnetite manganese chromite chromium copper cobalt
    nickel zinc tin vanadium fluorite pyrite
  ].freeze

  validates :source, presence: true
  validates :name, presence: true
  validates :external_id, uniqueness: { scope: :source }, allow_nil: true

  scope :by_source, ->(source) { where(source: source) }

  def all_terms
    (Array(commodities) + Array(minerals)).map { |t| t.to_s.strip.downcase }.reject(&:empty?).uniq
  end

  def ceramic_highlights
    all_terms.select { |term| CERAMIC_COMMODITIES.any? { |c| term.include?(c) } }
  end

  MRDS_SCORE_LABELS = {
    "A" => { label: "Grade A", title: "USGS MRDS Grade A: Thoroughly documented primary deposit record" },
    "B" => { label: "Grade B", title: "USGS MRDS Grade B: Well-documented deposit record" },
    "C" => { label: "Grade C", title: "USGS MRDS Grade C: Moderately documented prospect/occurrence" },
    "D" => { label: "Grade D", title: "USGS MRDS Grade D: Scant or reconnaissance-level documentation" },
    "E" => { label: "Grade E", title: "USGS MRDS Grade E: Minimal/unverified legacy record" }
  }.freeze

  def external_reference_url
    meta = raw_metadata.is_a?(Hash) ? raw_metadata : {}
    candidate = meta["url"].presence || meta["mindat_url"].presence
    if candidate.present? && candidate.to_s.match?(/\Ahttps?:\/\/\S+\z/i)
      return candidate.to_s
    end

    if source.to_s == "usgs_mrds" && external_id.present?
      "https://mrdata.usgs.gov/mrds/show-mrds.php?dep_id=#{ERB::Util.url_encode(external_id.to_s)}"
    elsif source.to_s == "mindat" && external_id.to_s.match?(/\A\d+\z/)
      "https://www.mindat.org/loc-#{external_id}.html"
    elsif source.to_s == "bc_minfile" && external_id.present?
      "https://minfile.gov.bc.ca/Summary.aspx?minfilno=#{ERB::Util.url_encode(external_id.to_s)}"
    end
  end

  def external_reference_label
    case source.to_s
    when "usgs_mrds"
      external_id.present? ? "MRDS ##{external_id}" : "USGS MRDS"
    when "mindat"
      external_id.present? ? "Mindat ##{external_id}" : "Mindat.org"
    when "osm_overpass"
      "OpenStreetMap"
    when "bc_minfile"
      external_id.present? ? "MINFILE ##{external_id}" : "BC MINFILE"
    when "egdi_minerals4eu"
      "EGDI Europe"
    when "bgs_britpits"
      "BGS BritPits"
    when "ga_ozmin"
      "GA OZMIN"
    when "intl_curated_atlas"
      "Survey Reference"
    else
      "Source Record"
    end
  end

  def development_status
    meta = raw_metadata.is_a?(Hash) ? raw_metadata : {}
    dev = meta["dev_stat"].to_s.strip.presence
    oper = meta["oper_type"].to_s.strip.presence
    return nil if dev.nil? && oper.nil?
    return dev if oper.nil? || oper.casecmp("unknown").zero? || dev&.downcase&.include?(oper.downcase)

    [ dev, oper ].compact.join(" · ")
  end

  def mrds_record_grade
    meta = raw_metadata.is_a?(Hash) ? raw_metadata : {}
    code = meta["score"].to_s.strip.upcase
    MRDS_SCORE_LABELS[code]
  end
end
