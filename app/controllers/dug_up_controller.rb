# frozen_string_literal: true

class DugUpController < ApplicationController
  include LocationResolving

  def show
    @material = Guidance::MaterialCatalog.normalize_dug_up_material(params[:material])
    @use = Guidance::MaterialCatalog.normalize_dug_up_use(params[:use])
    @material_info = Guidance::MaterialCatalog.dug_up_material_info(@material)
    @use_info = Guidance::MaterialCatalog.dug_up_use_info(@use)

    loc = resolve_location_params
    @lat = loc[:lat]
    @lng = loc[:lng]
    @location_label = loc[:label]
    @location_key = loc[:key]
    @location_entries = location_directory_payload

    geologic_unit = nil
    nearby_occurrences = []
    if @lat.present? && @lng.present?
      geologic_unit = GeologicUnit.best_covering_for(@lat, @lng)
      nearby_occurrences = MineralOccurrence.where.not(location: nil).within_radius(@lat, @lng, 75_000).limit(12).to_a
    end

    @checks_report = Guidance::PhysicalChecksAdvisor.call(material: @material, use: @use, path: :dug_up)
    @hazards = Guidance::HazardAdvisor.call(
      material: @material,
      use: @use,
      path: :dug_up,
      geologic_unit: geologic_unit,
      nearby_occurrences: nearby_occurrences
    )
  end
end
