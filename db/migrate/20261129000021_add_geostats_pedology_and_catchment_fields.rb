# frozen_string_literal: true

class AddGeostatsPedologyAndCatchmentFields < ActiveRecord::Migration[8.1]
  def change
    change_table :geologic_units, bulk: true do |t|
      t.string :map_scale
      t.decimal :b_age_ma, precision: 9, scale: 4
      t.decimal :t_age_ma, precision: 9, scale: 4
      t.integer :source_id
    end

    change_table :soil_profiles, bulk: true do |t|
      t.string :taxminalogy
      t.string :parent_material_kind
      t.string :parent_material_origin
      t.decimal :linear_extensibility_pct, precision: 5, scale: 2
    end

    change_table :user_samples, bulk: true do |t|
      t.geometry :upstream_catchment, limit: { srid: 4326, type: "geometry" }
      t.jsonb :catchment_metadata, default: {}, null: false
    end

    add_index :user_samples, :upstream_catchment, using: :gist
  end
end
