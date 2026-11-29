# frozen_string_literal: true

class AddSpatialProvenanceToAssayResults < ActiveRecord::Migration[8.1]
  def change
    add_column :assay_results, :spatial_provenance, :jsonb, default: {}, null: false
  end
end
