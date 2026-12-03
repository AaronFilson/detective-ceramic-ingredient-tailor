# frozen_string_literal: true

class SafetyMapController < ApplicationController
  include LocationResolving

  rate_limit to: 30, within: 1.minute, only: :overlay_data, with: -> {
    render json: { error: "Too many requests. Please wait a minute.", sites: [], sources_checked: [], ej: nil },
      status: :too_many_requests
  }

  def show
    loc = resolve_location_params
    @lat = loc[:lat]
    @lng = loc[:lng]
    @location_label = loc[:label]
    @location_key = loc[:key]
    @location_entries = location_directory_payload

    @radius_km = parse_radius(params[:radius_km])
    @material = params[:material].present? ? Guidance::MaterialCatalog.normalize_dug_up_material(params[:material]) : nil
    @use = params[:use].present? ? Guidance::MaterialCatalog.normalize_dug_up_use(params[:use]) : nil
    @target = params[:target].present? ? Guidance::MaterialCatalog.normalize_find_target(params[:target]) : nil

    @region_flags = if @lat.present? && @lng.present?
      {
        us: Locations::Directory.us_coordinates?(@lat, @lng),
        uk: Clients::InternationalGeologyClient.uk_coordinates?(@lat, @lng),
        england: Clients::InternationalGeologyClient.england_coordinates?(@lat, @lng),
        europe: Clients::RegionalMineralInventoryClient.europe_egdi_coordinates?(@lat, @lng)
      }
    else
      { us: false, uk: false, england: false, europe: false }
    end
  end

  def overlay_data
    coords = Locations::Directory.parse_lat_lng(params[:lat], params[:lng])
    unless coords
      return render json: {
        error: "Valid latitude and longitude are required.",
        sites: [],
        sources_checked: [],
        ej: nil,
        mineral_occurrences: [],
        alerts: []
      }, status: :unprocessable_entity
    end

    lat, lng = coords
    radius_km = parse_radius(params[:radius_km])
    material = params[:material].presence || "clay"
    use = params[:use].presence || "pottery"

    cached_ej = Clients::PedpEjscreenClient.read_cached(lat: lat, lng: lng, buffer_miles: 1.0)
    ej_thread = if cached_ej
      nil
    else
      Thread.new { Clients::PedpEjscreenClient.lookup(lat: lat, lng: lng, buffer_miles: 1.0, use_cache: false) }
    end

    hazard_result = Clients::EnvironmentalHazardClient.search_nearby(lat: lat, lng: lng, radius_km: radius_km)

    occurrences = MineralOccurrence
      .where.not(location: nil)
      .within_radius(lat, lng, [ radius_km, 25.0 ].max * 1000.0)
      .with_distance_from(lat, lng)
      .ordered_by_distance(lat, lng)
      .limit(20)
      .map { |occ| serialize_occurrence(occ) }

    ej_result = if cached_ej
      cached_ej
    else
      result = ej_thread.value
      Clients::PedpEjscreenClient.write_cached(lat: lat, lng: lng, buffer_miles: 1.0, result: result)
      result
    end

    all_alerts = Guidance::HazardAdvisor.call(
      material: material,
      use: use,
      path: :find,
      nearby_environmental_sites: hazard_result.sites,
      ej_summary: ej_result
    )
    overlay_alerts = all_alerts.select do |a|
      [ "Mapped Environmental & Cleanup Sites", "Community Environmental Screening (PEDP EJAM)" ].include?(a.category)
    end

    render json: {
      lat: lat,
      lng: lng,
      radius_km: hazard_result.radius_km,
      region_flags: {
        us: Locations::Directory.us_coordinates?(lat, lng),
        uk: Clients::InternationalGeologyClient.uk_coordinates?(lat, lng),
        england: Clients::InternationalGeologyClient.england_coordinates?(lat, lng),
        europe: Clients::RegionalMineralInventoryClient.europe_egdi_coordinates?(lat, lng)
      },
      sites: hazard_result.sites,
      sources_checked: hazard_result.sources_checked,
      ej: serialize_ej(ej_result),
      mineral_occurrences: occurrences,
      alerts: overlay_alerts.map { |a| { severity: a.severity.to_s, category: a.category, title: a.title, detail: a.detail, action: a.action } },
      google_maps_url: helpers.google_maps_satellite_url(lat, lng, zoom: 16)
    }
  end

  private

  def parse_radius(raw)
    return 5.0 if raw.blank?

    val = Float(raw)
    val.finite? ? val.clamp(1.0, 15.0) : 5.0
  rescue ArgumentError, TypeError
    5.0
  end

  def serialize_occurrence(occ)
    dist_m = occ.respond_to?(:has_attribute?) && occ.has_attribute?(:distance_meters) ? occ.read_attribute(:distance_meters) : nil
    {
      id: occ.id,
      name: occ.name,
      source: helpers.source_badge_label(occ.source),
      deposit_type: occ.deposit_type,
      commodities: Array(occ.commodities).first(6),
      latitude: occ.latitude,
      longitude: occ.longitude,
      distance_km: dist_m ? (dist_m.to_f / 1000.0).round(2) : nil
    }
  end

  def serialize_ej(ej_result)
    return nil unless ej_result

    {
      status: ej_result.status,
      buffer_miles: ej_result.buffer_miles,
      source_name: ej_result.source_name,
      portal_url: ej_result.portal_url,
      report_url: ej_result.report_url,
      elevated_count: ej_result.elevated_count,
      message: ej_result.message,
      indicators: ej_result.indicators
    }
  end
end
