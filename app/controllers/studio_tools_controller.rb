# frozen_string_literal: true

class StudioToolsController < ApplicationController
  include LocationResolving

  def show
    loc = resolve_location_params
    @lat = loc[:lat]
    @lng = loc[:lng]
    @location_label = loc[:label]
    @location_key = loc[:key]
    @material = params[:material].present? ? Guidance::MaterialCatalog.normalize_dug_up_material(params[:material]) : nil
    @use = params[:use].present? ? Guidance::MaterialCatalog.normalize_dug_up_use(params[:use]) : nil
    @target = params[:target].present? ? Guidance::MaterialCatalog.normalize_find_target(params[:target]) : nil

    @troubleshooter_entries = Guidance::TroubleshooterCatalog.all
    @troubleshooter_categories = Guidance::TroubleshooterCatalog::CATEGORIES
    @blend_presets = Guidance::BlendPresets.all
    @oxide_molar_weights = CeramicOxides::ALL_OXIDE_MOLAR_WEIGHTS
    @oxide_groups = CeramicOxides::ALL_OXIDE_GROUPS
  end
end
