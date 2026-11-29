# frozen_string_literal: true

class AddRockhoundMineralogyAndPersonaMode < ActiveRecord::Migration[8.1]
  def change
    add_column :studio_settings, :workbench_persona, :string, null: false, default: "studio"

    change_table :field_observations, bulk: true do |t|
      t.string  :hcl_powder_fizz
      t.decimal :mohs_hardness, precision: 3, scale: 1
      t.string  :streak_color
      t.string  :cleavage_habit
      t.decimal :specific_gravity, precision: 4, scale: 2
      t.string  :magnet_response
      t.string  :uv_fluorescence
      t.string  :rock_texture
      t.integer :target_mesh_size
    end
  end
end
