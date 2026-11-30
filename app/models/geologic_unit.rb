# frozen_string_literal: true

class GeologicUnit < ApplicationRecord
  IGNORED_LITHOLOGY_KEYS = %w[
    id lith_id unit_id prop proportion color colour descrip description refs scale
    ref_title ref_authors ref_year ref_source isbn_doi b_int_name t_int_name url
    provider_code provider_label
  ].freeze
  QUATERNARY_MAX_MA = 2.58
  SCALE_PRIORITY = { "large" => 0, "medium" => 1, "small" => 2, "tiny" => 3 }.freeze
  SURFICIAL_SEDIMENT_PATTERN = /\b(?:alluvi|glacial|till|drift|loess|surficial|unconsolidated|lacustrine|fluvial|colluvi|marsh|peat|estuarin|clay|silt|sand|gravel|mud)\w*\b/i
  CRYSTALLINE_BEDROCK_PATTERN = /\b(?:granit|granodiorit|basalt|andesit|rhyolit|dacit|obsidian|pumic|scoria|tuff|ignimbrit|gabbro|diorit|diabas|dolerit|anorthosit|gneiss|schist|limestone|dolomit|marble|sandstone|quartzite|slate|pegmatit|syenit|peridotit|serpentinit|dunit)\w*\b/i
  MAP_SCALE_LABELS = {
    "large" => "1:24k–1:62.5k (Large-scale)",
    "medium" => "1:100k–1:250k (Medium-scale)",
    "small" => "1:500k–1:1M (Small-scale)",
    "tiny" => "<1:1M (Compilation)"
  }.freeze

  has_many :user_samples, dependent: :nullify

  validates :macrostrat_id, presence: true, uniqueness: true

  def self.best_covering_for(lat, lng, material_category: nil)
    return nil if lat.blank? || lng.blank?

    candidates = where(
      "boundary IS NOT NULL AND ST_Covers(ST_MakeValid(boundary), ST_SetSRID(ST_MakePoint(?, ?), 4326))",
      lng.to_f,
      lat.to_f
    ).to_a
    return nil if candidates.empty?

    cat = material_category.to_s
    candidates.min_by do |u|
      cat_rank = if cat == "crushed_rock"
        u.pre_quaternary_bedrock? ? 0 : (u.quaternary_surficial? ? 2 : 1)
      elsif cat == "wild_clay"
        u.quaternary_surficial? ? 0 : 1
      else
        1
      end
      scale_rank = SCALE_PRIORITY.fetch(u.map_scale.to_s.downcase, 2)
      [ cat_rank, scale_rank, u.id.to_i ]
    end
  end

  # Extracts an array of unique, downcased lithology terms from the flexible
  # Macrostrat lithology JSONB payload (handles nested arrays, hashes,
  # parenthetical modifiers like "continental glacial (sand, gravel) till",
  # and "Major:{basalt,andesite}, Minor:{tuff}" formatted strings).
  def lithology_terms
    extract_terms(lithology).uniq
  end

  def quaternary_surficial?
    terms = lithology_terms
    return true if terms.any? { |t| t.match?(SURFICIAL_SEDIMENT_PATTERN) }
    return false if terms.any? { |t| t.match?(CRYSTALLINE_BEDROCK_PATTERN) }
    return true if t_age_ma.present? && t_age_ma.to_f <= QUATERNARY_MAX_MA && (b_age_ma.nil? || b_age_ma.to_f <= 5.33)

    age.to_s.match?(/\b(?:quaternary|holocene|pleistocene)\b/i)
  end

  def pre_quaternary_bedrock?
    return true if b_age_ma.present? && b_age_ma.to_f > QUATERNARY_MAX_MA && (t_age_ma.nil? || t_age_ma.to_f > QUATERNARY_MAX_MA)

    terms = lithology_terms
    terms.any? { |t| t.match?(CRYSTALLINE_BEDROCK_PATTERN) } &&
      !terms.any? { |t| t.match?(/\b(?:alluvi|glacial|till|drift|loess|surficial|unconsolidated)\w*\b/i) }
  end

  def macrostrat_sift_url
    meta = lithology.is_a?(Hash) ? lithology : {}
    if meta["provider_code"].present? && meta["url"].to_s.match?(/\Ahttps?:\/\/\S+\z/i)
      return meta["url"].to_s
    end

    "https://macrostrat.org/sift/#/map_object/#{macrostrat_id}"
  end

  def external_unit_badge_label
    meta = lithology.is_a?(Hash) ? lithology : {}
    meta["provider_label"].presence || "Macrostrat ##{macrostrat_id}"
  end

  def macrostrat_source_url
    source_id.present? ? "https://macrostrat.org/sift/#/source/#{source_id}" : nil
  end

  def chronostratigraphic_age_bounds
    return nil if b_age_ma.nil? && t_age_ma.nil?

    b_str = format_ma(b_age_ma)
    t_str = format_ma(t_age_ma)
    if b_str && t_str
      b_str == t_str ? "#{b_str} Ma" : "#{b_str}–#{t_str} Ma"
    else
      "#{b_str || t_str} Ma"
    end
  end

  def map_scale_label
    MAP_SCALE_LABELS[map_scale.to_s.downcase]
  end

  def primary_reference_summary
    meta = lithology.is_a?(Hash) ? lithology : {}
    author_year = [ meta["ref_authors"].presence, meta["ref_year"].presence ? "(#{meta["ref_year"]})" : nil ].compact.join(" ")
    title = meta["ref_title"].presence || meta["ref_source"].presence
    explicit = [ author_year.presence, title ].compact.join(" — ")
    return explicit.truncate(150) if explicit.present?

    refs = meta["refs"]
    case refs
    when Array
      formatted = refs.filter_map do |entry|
        if entry.is_a?(Hash)
          [ entry["authors"] || entry["author"], entry["year"] ? "(#{entry["year"]})" : nil, entry["title"] || entry["ref"] ].compact.join(" ").presence
        elsif entry.to_s.strip.present?
          entry.to_s.strip.match?(/\A\d+\z/) ? "Ref ##{entry}" : entry.to_s.strip
        end
      end
      formatted.any? ? formatted.first(3).join("; ").truncate(150) : nil
    when String
      refs.strip.present? ? refs.strip.truncate(150) : nil
    end
  end

  private

  def format_ma(val)
    return nil if val.nil?

    f = val.to_f
    if f >= 10.0
      format("%.1f", f).sub(/\.0\z/, "")
    elsif f >= 1.0
      format("%.2f", f).sub(/\.?0+\z/, "")
    else
      format("%.3f", f).sub(/\.?0+\z/, "")
    end
  end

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
