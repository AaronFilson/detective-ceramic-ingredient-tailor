# frozen_string_literal: true

class FindController < ApplicationController
  include LocationResolving

  rate_limit to: 10, within: 1.minute, only: :refresh_occurrences, with: -> {
    redirect_back fallback_location: find_path, alert: "Please wait a minute before refreshing mineral records again."
  }

  def show
    @target = Guidance::MaterialCatalog.normalize_find_target(params[:target])
    @target_info = Guidance::MaterialCatalog.find_target_info(@target)

    loc = resolve_location_params
    @lat = loc[:lat]
    @lng = loc[:lng]
    @location_label = loc[:label]
    @location_key = loc[:key]
    @location_entries = location_directory_payload

    if @lat.present? && @lng.present?
      @overview = Area::RegionalOverviewService.call(
        lat: @lat,
        lng: @lng,
        include_soil: @target_info[:include_soil],
        material_category: @target_info[:include_soil] ? "wild_clay" : "crushed_rock"
      )
    end

    @checks_report = Guidance::PhysicalChecksAdvisor.call(
      material: @target_info[:material],
      use: @target_info[:use],
      path: :find
    )
    @hazards = Guidance::HazardAdvisor.call(
      material: @target_info[:material],
      use: @target_info[:use],
      path: :find,
      geologic_unit: @overview&.geologic_unit,
      nearby_occurrences: @overview&.mineral_occurrences
    )
  end

  def refresh_occurrences
    target = Guidance::MaterialCatalog.normalize_find_target(params[:target])
    loc = resolve_location_params

    unless loc[:lat].present? && loc[:lng].present?
      return redirect_to find_path(target: target), alert: "Choose a location before refreshing documented mineral records."
    end

    records = MineralOccurrenceLookupJob.perform_now(loc[:lat], loc[:lng], radius_km: 50)
    notice = if records.any?
      "Refreshed #{records.size} documented mineral / quarry record(s) from public inventories."
    else
      "Checked public mineral inventories (USGS MRDS / regional portals); no new records were returned in a 50 km radius."
    end

    redirect_to find_path(
      target: target,
      lat: loc[:lat],
      lng: loc[:lng],
      location_label: loc[:label],
      location_key: loc[:key]
    ), notice: notice
  rescue StandardError => e
    Rails.logger.warn("[FindController] Mineral occurrence refresh failed (#{e.class}): #{e.message}")
    redirect_to find_path(
      target: target,
      lat: loc[:lat],
      lng: loc[:lng],
      location_label: loc[:label],
      location_key: loc[:key]
    ), alert: "Could not reach live mineral inventory servers right now; showing cached records."
  end
end
