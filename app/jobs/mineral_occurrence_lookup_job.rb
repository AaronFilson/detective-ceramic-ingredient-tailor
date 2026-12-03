# frozen_string_literal: true

class MineralOccurrenceLookupJob < ApplicationJob
  queue_as :default

  DEFAULT_RADIUS_KM = 50
  STATUS_TTL = 5.minutes

  def self.status_cache_key(token)
    "mineral_occurrence_refresh:#{token}"
  end

  def perform(lat, lng, radius_km: DEFAULT_RADIUS_KM, status_token: nil)
    return [] if lat.blank? || lng.blank?

    write_status(status_token, status: "running")

    results = []
    results.concat(
      Array(
        Clients::UsgsMrdsClient.search_nearby(
          lat: lat,
          lng: lng,
          radius_km: radius_km,
          max_features: 200
        )
      )
    )

    if defined?(Clients::RegionalMineralInventoryClient) &&
        Clients::RegionalMineralInventoryClient.supported_coordinates?(lat.to_f, lng.to_f)
      results.concat(
        Array(
          Clients::RegionalMineralInventoryClient.search_nearby(
            lat: lat,
            lng: lng,
            radius_km: radius_km
          )
        )
      )
    end

    if !Locations::Directory.us_coordinates?(lat.to_f, lng.to_f) && defined?(Clients::OverpassQuarryClient)
      results.concat(
        Array(
          Clients::OverpassQuarryClient.search_nearby(
            lat: lat,
            lng: lng,
            radius_km: radius_km
          )
        )
      )
    end

    if Clients::MindatClient.configured?
      results.concat(
        Array(
          Clients::MindatClient.search_nearby(
            lat: lat,
            lng: lng,
            radius_km: radius_km
          )
        )
      )
    end

    unique = results.uniq(&:id)
    write_status(status_token, status: "completed", count: unique.size)
    unique
  rescue StandardError => e
    write_status(status_token, status: "failed", error: e.message)
    raise
  end

  private

  def write_status(token, payload)
    return if token.blank?

    Rails.cache.write(self.class.status_cache_key(token), payload, expires_in: STATUS_TTL)
  end
end
