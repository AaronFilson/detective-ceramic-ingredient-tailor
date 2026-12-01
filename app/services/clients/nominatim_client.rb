# frozen_string_literal: true

require "faraday"
require "json"

module Clients
  # Lightweight, polite OpenStreetMap Nominatim place-search client used only when
  # the user explicitly searches for a town, city, or postal area not in the curated list.
  class NominatimClient
    BASE_URL = "https://nominatim.openstreetmap.org"
    SEARCH_PATH = "/search"
    USER_AGENT = "DCI-Tailor/2.0 (https://dci-tailor.glazecalcapp.com)"
    CACHE_TTL = 24.hours
    DEFAULT_OPEN_TIMEOUT = 3
    DEFAULT_TIMEOUT = 5

    def self.search(query, limit: 6, **options)
      new(**options).search(query, limit: limit)
    end

    def initialize(connection: nil, open_timeout: DEFAULT_OPEN_TIMEOUT, timeout: DEFAULT_TIMEOUT, logger: Rails.logger)
      @connection = connection
      @open_timeout = open_timeout
      @timeout = timeout
      @logger = logger
    end

    def search(query, limit: 6)
      q = query.to_s.strip
      return [] if q.length < 2

      cache_key = "nominatim:search:v1:#{q.downcase}:#{limit.to_i.clamp(1, 10)}"
      Rails.cache.fetch(cache_key, expires_in: CACHE_TTL) do
        fetch_results(q, limit: limit.to_i.clamp(1, 10))
      end
    rescue StandardError => e
      @logger&.warn("[Clients::NominatimClient] search failed (#{e.class}): #{e.message}")
      []
    end

    private

    def fetch_results(query, limit:)
      response = connection.get(SEARCH_PATH) do |req|
        req.params["q"] = query
        req.params["format"] = "jsonv2"
        req.params["limit"] = limit
        req.params["addressdetails"] = 1
      end

      return [] unless response.status == 200

      rows = JSON.parse(response.body.to_s)
      return [] unless rows.is_a?(Array)

      rows.filter_map { |row| normalize_row(row) }
    end

    def normalize_row(row)
      return nil unless row.is_a?(Hash)

      lat = Float(row["lat"])
      lng = Float(row["lon"])
      return nil unless lat.finite? && lng.finite? && lat.between?(-90.0, 90.0) && lng.between?(-180.0, 180.0)

      addr = row["address"].is_a?(Hash) ? row["address"] : {}
      name = row["name"].presence ||
        addr["city"] || addr["town"] || addr["village"] || addr["county"] ||
        row["display_name"].to_s.split(",").first&.strip
      region = addr["state"] || addr["region"] || addr["province"] || addr["county"]
      country = addr["country"]
      return nil if name.blank?

      {
        key: "nominatim_#{row['place_id']}",
        name: name.to_s.strip,
        region: region.to_s.strip.presence,
        country: country.to_s.strip.presence,
        lat: lat.round(5),
        lng: lng.round(5),
        source: "nominatim"
      }
    rescue ArgumentError, TypeError
      nil
    end

    def connection
      @connection ||= Faraday.new(url: BASE_URL) do |f|
        f.headers["User-Agent"] = USER_AGENT
        f.headers["Accept"] = "application/json"
        f.options.open_timeout = @open_timeout
        f.options.timeout = @timeout
        f.adapter Faraday.default_adapter
      end
    end
  end
end
