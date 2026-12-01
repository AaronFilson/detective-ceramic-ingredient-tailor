# frozen_string_literal: true

class LocationsController < ApplicationController
  rate_limit to: 30, within: 1.minute, only: :search, with: -> { render json: { results: [] }, status: :too_many_requests }

  def search
    q = params[:q].to_s.strip
    include_remote = ActiveModel::Type::Boolean.new.cast(params[:remote])

    results = []

    if (coords = Locations::Directory.parse_coordinates(q))
      lat, lng = coords
      results << {
        key: "custom_coords",
        name: format("Coordinates %.4f, %.4f", lat, lng),
        region: nil,
        country: nil,
        lat: lat,
        lng: lng,
        display_label: format("%.4f, %.4f", lat, lng),
        source: "coordinates"
      }
    else
      curated = Locations::Directory.search(q, limit: 12).map do |entry|
        entry.merge(display_label: Locations::Directory.format_label(entry), source: "curated")
      end
      results.concat(curated)

      if (include_remote || curated.empty?) && q.length >= 3
        remote_hits = Clients::NominatimClient.search(q, limit: 6).map do |entry|
          entry.merge(display_label: Locations::Directory.format_label(entry))
        end
        results.concat(remote_hits)
      end
    end

    render json: { results: results.first(15) }
  end
end
