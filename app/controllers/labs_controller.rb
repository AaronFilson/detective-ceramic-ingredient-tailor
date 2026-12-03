# frozen_string_literal: true

class LabsController < ApplicationController
  include LocationResolving

  def index
    @material = params[:material].present? ? Guidance::MaterialCatalog.normalize_dug_up_material(params[:material]) : nil
    @use = params[:use].present? ? Guidance::MaterialCatalog.normalize_dug_up_use(params[:use]) : nil
    @region_filter = params[:region].presence || "all"
    @query = params[:q].to_s.strip
    @single_sample_only = params[:single_sample] == "1"

    loc = resolve_location_params
    @lat = loc[:lat]
    @lng = loc[:lng]
    @location_label = loc[:label]
    @location_key = loc[:key]
    @location_entries = location_directory_payload

    @order_guide = Guidance::LabDirectory.what_to_order(material: @material, use: @use)
    @prep_steps = Guidance::LabDirectory.sample_prep_steps(material: @material)
    @labs = Guidance::LabDirectory.search(
      lat: @lat,
      lng: @lng,
      query: @query,
      region: @region_filter,
      single_sample_only: @single_sample_only
    )
  end
end
