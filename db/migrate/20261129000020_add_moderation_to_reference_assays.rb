# frozen_string_literal: true

class AddModerationToReferenceAssays < ActiveRecord::Migration[8.1]
  def change
    add_column :reference_assays, :moderation_status, :integer, default: 0, null: false
    add_column :reference_assays, :flagged_count, :integer, default: 0, null: false
    add_column :reference_assays, :flagged_reason, :string
    add_column :reference_assays, :flagged_at, :datetime
    add_column :reference_assays, :flagged_by_user_id, :bigint
    add_column :reference_assays, :moderated_by_user_id, :bigint
    add_column :reference_assays, :moderated_at, :datetime
    add_column :reference_assays, :moderation_notes, :string

    add_index :reference_assays, :moderation_status
    add_foreign_key :reference_assays, :users, column: :flagged_by_user_id, on_delete: :nullify
    add_foreign_key :reference_assays, :users, column: :moderated_by_user_id, on_delete: :nullify
  end
end
