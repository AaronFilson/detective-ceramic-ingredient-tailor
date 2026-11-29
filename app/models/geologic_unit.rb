# frozen_string_literal: true

class GeologicUnit < ApplicationRecord
  IGNORED_LITHOLOGY_KEYS = %w[id lith_id unit_id prop proportion color colour descrip description refs scale].freeze
  QUATERNARY_MAX_MA = 2.58

  has_many :user_samples, dependent: :nullify

  validates :macrostrat_id, presence: true, uniqueness: true

  # Extracts an array of unique, downcased lithology terms from the flexible
  # Macrostrat lithology JSONB payload (handles nested arrays, hashes,
  # parenthetical modifiers like "continental glacial (sand, gravel) till",
  # and "Major:{basalt,andesite}, Minor:{tuff}" formatted strings).
  def lithology_terms
    extract_terms(lithology).uniq
  end

  def quaternary_surficial?
    return true if t_age_ma.present? && t_age_ma.to_f <= QUATERNARY_MAX_MA && (b_age_ma.nil? || b_age_ma.to_f <= 5.33)
    return true if age.to_s.match?(/\b(?:quaternary|holocene|pleistocene)\b/i)

    lithology_terms.any? { |t| t.match?(/\b(?:alluvi|glacial|till|drift|loess|surficial|unconsolidated|lacustrine)\w*\b/i) }
  end

  def pre_quaternary_bedrock?
    return true if b_age_ma.present? && b_age_ma.to_f > QUATERNARY_MAX_MA && (t_age_ma.nil? || t_age_ma.to_f > QUATERNARY_MAX_MA)

    lithology_terms.any? do |t|
      t.match?(/\b(?:granit|granodiorit|basalt|andesit|rhyolit|dacit|gabbro|diorit|gneiss|schist|limestone|dolomit|marble|sandstone|quartzite|slate|pegmatit|syenit|peridotit|serpentinit|dunit)\w*\b/i)
    end
  end

  private

  def extract_terms(obj)
    case obj
    when Hash
      obj.flat_map do |key, val|
        key_str = key.to_s.downcase
        next [] if IGNORED_LITHOLOGY_KEYS.include?(key_str) || key_str.end_with?("_id")

        extract_terms(val)
      end
    when Array
      obj.flat_map { |item| extract_terms(item) }
    when String
      parse_lithology_string(obj)
    else
      []
    end
  end

  def parse_lithology_string(raw)
    cleaned = raw.gsub(/\b(?:major|minor|unclassified|incidental)\s*:/i, "")
    parenthetical_terms = []

    without_parens = cleaned.gsub(/\(([^()]*)\)/) do
      inner = Regexp.last_match(1).to_s
      parenthetical_terms.concat(split_clean_tokens(inner))
      " "
    end

    (split_clean_tokens(without_parens) + parenthetical_terms).reject(&:empty?)
  end

  def split_clean_tokens(str)
    str
      .split(/[,;|\{\}\[\]\(\)]+/)
      .map { |term| term.gsub(/\s+/, " ").strip.downcase }
      .reject(&:empty?)
  end
end
