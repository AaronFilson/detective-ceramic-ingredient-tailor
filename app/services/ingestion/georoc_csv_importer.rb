# frozen_string_literal: true

module Ingestion
  class GeorocCsvImporter < BaseCsvImporter
    HEADER_HINT_PATTERN = /\b(?:sample[\s_-]?name|sample[\s_-]?id|sio2|al2o3|latitude)\b/i
    FOOTER_START_PATTERN = /\A\s*"?(?:references\s*:|download(?:ed)?\s+from\s+georoc|abbreviations?\s*:|criteria\s*:)/i

    POINT_LATITUDE_KEYS = %w[latitude lat lat_dd lat_wgs84 dec_lat latitude_dd y].freeze
    MIN_LATITUDE_KEYS = %w[latitude_min lat_min].freeze
    MAX_LATITUDE_KEYS = %w[latitude_max lat_max].freeze

    POINT_LONGITUDE_KEYS = %w[longitude lng lon long lon_dd lng_dd long_dd lon_wgs84 dec_long dec_lon longitude_dd x].freeze
    MIN_LONGITUDE_KEYS = %w[longitude_min lon_min lng_min].freeze
    MAX_LONGITUDE_KEYS = %w[longitude_max lon_max lng_max].freeze

    protected

    def default_source
      "georoc"
    end

    def default_sample_media
      "igneous_rock"
    end

    def external_id_keys
      %w[igsn unique_id external_id sample_id sample_name id]
    end

    def rock_type_keys
      %w[rock_name rock_type rock_texture lithology material]
    end

    def latitude_keys
      POINT_LATITUDE_KEYS + MIN_LATITUDE_KEYS + MAX_LATITUDE_KEYS
    end

    def longitude_keys
      POINT_LONGITUDE_KEYS + MIN_LONGITUDE_KEYS + MAX_LONGITUDE_KEYS
    end

    def extract_coordinate(normalized_row, candidate_keys, range)
      if candidate_keys.equal?(latitude_keys) || candidate_keys == latitude_keys
        point = super(normalized_row, POINT_LATITUDE_KEYS, range)
        return point unless point.nil?

        min_v = super(normalized_row, MIN_LATITUDE_KEYS, range)
        max_v = super(normalized_row, MAX_LATITUDE_KEYS, range)
        if !min_v.nil? && !max_v.nil?
          mid = ((min_v + max_v) / 2.0).round(6)
          return mid if range.cover?(mid)
        end
        return min_v || max_v
      elsif candidate_keys.equal?(longitude_keys) || candidate_keys == longitude_keys
        point = super(normalized_row, POINT_LONGITUDE_KEYS, range)
        return point unless point.nil?

        min_v = super(normalized_row, MIN_LONGITUDE_KEYS, range)
        max_v = super(normalized_row, MAX_LONGITUDE_KEYS, range)
        if !min_v.nil? && !max_v.nil?
          mid = if min_v > max_v
            # Antimeridian crossing (e.g. min_lng = 179.4, max_lng = -179.4 -> +180.0, not 0.0!)
            wrapped = ((min_v + max_v + 360.0) / 2.0)
            (wrapped > 180.0 ? wrapped - 360.0 : wrapped).round(6)
          else
            ((min_v + max_v) / 2.0).round(6)
          end
          return mid if range.cover?(mid)
        end
        return min_v || max_v
      end

      super
    end

    def strip_preamble(content)
      lines = content.lines
      header_idx = lines.index do |line|
        (line.include?(",") || line.include?("\t")) && line.match?(HEADER_HINT_PATTERN)
      end
      return content if header_idx.nil? || header_idx.zero?

      lines[header_idx..].join
    end

    # GEOROC downloads append References / Download metadata blocks below the tabular rows.
    def strip_footer(content)
      lines = content.lines
      return content if lines.length <= 1

      footer_idx = lines[1..].index { |line| line.match?(FOOTER_START_PATTERN) }
      return content if footer_idx.nil?

      lines[0..footer_idx].join
    end
  end
end
