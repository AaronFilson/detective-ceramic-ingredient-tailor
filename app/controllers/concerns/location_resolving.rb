# frozen_string_literal: true

module LocationResolving
  extend ActiveSupport::Concern

  private

  def resolve_location_params
    key = params[:location_key].to_s.strip.presence
    if key.present? && (entry = Locations::Directory.find(key))
      return {
        lat: entry[:lat],
        lng: entry[:lng],
        label: Locations::Directory.format_label(entry),
        key: entry[:key]
      }
    end

    coords = Locations::Directory.parse_lat_lng(params[:lat], params[:lng]) ||
      Locations::Directory.parse_coordinates(params[:location_query])

    if coords
      lat, lng = coords
      label = params[:location_label].to_s.strip.presence ||
        format("%.4f, %.4f", lat, lng)
      return { lat: lat, lng: lng, label: label, key: nil }
    end

    { lat: nil, lng: nil, label: params[:location_label].to_s.strip.presence, key: nil }
  end

  def location_directory_payload
    @location_directory_payload ||= Locations::Directory.all.map do |entry|
      entry.merge(display_label: Locations::Directory.format_label(entry))
    end
  end
end
