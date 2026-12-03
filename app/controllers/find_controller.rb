# frozen_string_literal: true

class FindController < ApplicationController
  include LocationResolving

  rate_limit to: 10, within: 1.minute, only: :refresh_occurrences, with: -> {
    respond_to do |format|
      format.json { render json: { status: "rate_limited", error: "Please wait a minute before refreshing mineral records again." }, status: :too_many_requests }
      format.html { redirect_back fallback_location: find_path, alert: "Please wait a minute before refreshing mineral records again." }
    end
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
    @refresh_token = params[:refresh_token].to_s.match(/\A[0-9a-f]{24}\z/).to_s.presence

    if @lat.present? && @lng.present?
      @overview = Area::RegionalOverviewService.call(
        lat: @lat,
        lng: @lng,
        include_soil: @target_info[:include_soil],
        material_category: @target_info[:include_soil] ? "wild_clay" : "crushed_rock",
        target: @target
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
      nearby_occurrences: Array(@overview&.mineral_occurrences) + Array(@overview&.other_mineral_occurrences)
    )
  end

  def refresh_occurrences
    target = Guidance::MaterialCatalog.normalize_find_target(params[:target])
    loc = resolve_location_params

    unless loc[:lat].present? && loc[:lng].present?
      return respond_to do |format|
        format.json { render json: { status: "error", error: "Choose a location first." }, status: :unprocessable_entity }
        format.html { redirect_to find_path(target: target), alert: "Choose a location before refreshing documented mineral records." }
      end
    end

    token = SecureRandom.hex(12)
    Rails.cache.write(
      MineralOccurrenceLookupJob.status_cache_key(token),
      { status: "queued" },
      expires_in: MineralOccurrenceLookupJob::STATUS_TTL
    )
    MineralOccurrenceLookupJob.perform_later(loc[:lat], loc[:lng], radius_km: 50, status_token: token)

    respond_to do |format|
      format.json do
        render json: {
          status: "queued",
          token: token,
          status_url: find_refresh_status_path(token: token)
        }, status: :accepted
      end
      format.html do
        redirect_to find_path(
          target: target,
          lat: loc[:lat],
          lng: loc[:lng],
          location_label: loc[:label],
          location_key: loc[:key],
          refresh_token: token
        ), notice: "Querying public mineral inventories (USGS MRDS / regional portals / OSM) in the background…"
      end
    end
  rescue StandardError => e
    Rails.logger.warn("[FindController] Mineral occurrence refresh failed (#{e.class}): #{e.message}")
    respond_to do |format|
      format.json { render json: { status: "failed", error: "Could not queue mineral inventory refresh right now." }, status: :service_unavailable }
      format.html do
        redirect_to find_path(
          target: target,
          lat: loc[:lat],
          lng: loc[:lng],
          location_label: loc[:label],
          location_key: loc[:key]
        ), alert: "Could not reach live mineral inventory servers right now; showing cached records."
      end
    end
  end

  def refresh_status
    token = params[:token].to_s
    unless token.match?(/\A[0-9a-f]{24}\z/)
      return render json: { status: "invalid" }, status: :bad_request
    end

    payload = Rails.cache.read(MineralOccurrenceLookupJob.status_cache_key(token)) || { status: "unknown" }
    render json: payload
  end
end
