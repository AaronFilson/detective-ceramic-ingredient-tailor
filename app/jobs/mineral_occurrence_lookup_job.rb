# frozen_string_literal: true

class MineralOccurrenceLookupJob < ApplicationJob
  queue_as :default

  DEFAULT_RADIUS_KM = 50

  def perform(lat, lng, radius_km: DEFAULT_RADIUS_KM)
    return [] if lat.blank? || lng.blank?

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

    if !Clients::UsgsNldiClient.us_coordinates?(lat.to_f, lng.to_f) && defined?(Clients::OverpassQuarryClient)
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

    results.uniq(&:id)
  end
end
