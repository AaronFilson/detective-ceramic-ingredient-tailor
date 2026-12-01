# frozen_string_literal: true

class RemoveLegacyInferenceAndStudioTables < ActiveRecord::Migration[8.1]
  def up
    remove_foreign_key :reference_assays, :users, column: :flagged_by_user_id, if_exists: true
    remove_foreign_key :reference_assays, :users, column: :moderated_by_user_id, if_exists: true
    remove_foreign_key :reference_assays, :users, column: :promoted_by_user_id, if_exists: true

    drop_table :assay_results, if_exists: true
    drop_table :field_observations, if_exists: true
    drop_table :user_samples, if_exists: true
    drop_table :studio_settings, if_exists: true
    drop_table :api_tokens, if_exists: true
    drop_table :sessions, if_exists: true
    drop_table :users, if_exists: true
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
