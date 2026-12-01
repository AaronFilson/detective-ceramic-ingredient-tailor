# frozen_string_literal: true

class HomeController < ApplicationController
  include LocationResolving

  def index
    @dug_up_materials = Guidance::MaterialCatalog::DUG_UP_MATERIALS
    @dug_up_uses = Guidance::MaterialCatalog::DUG_UP_USES
    @find_targets = Guidance::MaterialCatalog::FIND_TARGETS
    @location_entries = location_directory_payload
  end
end
