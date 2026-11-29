# frozen_string_literal: true

module Admin
  class ReferenceAssaysController < BaseController
    FILTERS = %w[flagged community hidden all].freeze

    def index
      @filter = FILTERS.include?(params[:filter].to_s) ? params[:filter].to_s : "flagged"
      @counts = {
        flagged: ReferenceAssay.flagged.count,
        community: ReferenceAssay.community_contributed.count,
        hidden: ReferenceAssay.hidden.count,
        all: ReferenceAssay.count
      }

      scope = ReferenceAssay.includes(:promoted_by_user, :flagged_by_user, :moderated_by_user)
      scope = case @filter
      when "flagged"
        scope.flagged.order(flagged_count: :desc, flagged_at: :desc, id: :desc)
      when "community"
        scope.community_contributed.order(updated_at: :desc, id: :desc)
      when "hidden"
        scope.hidden.order(moderated_at: :desc, id: :desc)
      else
        scope.order(updated_at: :desc, id: :desc)
      end

      @assays = scope.limit(100)
    end

    def update
      @assay = ReferenceAssay.find(params[:id])
      notes = params[:moderation_notes].to_s.strip.truncate(500).presence
      action_kind = params[:moderation_action].to_s

      case action_kind
      when "approve"
        @assay.update!(
          moderation_status: :approved,
          flagged_reason: nil,
          flagged_count: 0,
          flagged_at: nil,
          flagged_by_user_id: nil,
          moderated_by_user: current_user,
          moderated_at: Time.current,
          moderation_notes: notes
        )
        redirect_to admin_reference_assays_path(filter: params[:filter]),
          notice: "Assay ##{@assay.id} (#{@assay.display_title}) approved and visible in the Spatial Atlas."
      when "hide"
        @assay.update!(
          moderation_status: :hidden,
          moderated_by_user: current_user,
          moderated_at: Time.current,
          moderation_notes: notes || @assay.flagged_reason
        )
        redirect_to admin_reference_assays_path(filter: params[:filter]),
          notice: "Assay ##{@assay.id} (#{@assay.display_title}) hidden from public Atlas and spatial estimator."
      else
        redirect_to admin_reference_assays_path(filter: params[:filter]),
          alert: "Unknown moderation action."
      end
    end

    def destroy
      @assay = ReferenceAssay.find(params[:id])
      title = @assay.display_title

      ReferenceAssay.transaction do
        AssayResult.where(reference_assay_id: @assay.id).update_all(
          reference_assay_id: nil,
          promoted_to_reference: false,
          updated_at: Time.current
        )
        @assay.destroy!
      end

      redirect_to admin_reference_assays_path(filter: params[:filter]),
        notice: "Assay \"#{title}\" permanently deleted from ReferenceAssay."
    end
  end
end
