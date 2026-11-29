# frozen_string_literal: true

class AccountsController < ApplicationController
  before_action :require_authentication

  rate_limit to: 10, within: 3.minutes, only: %i[update destroy], with: -> {
    redirect_to account_path, alert: "Too many account security attempts. Please wait a few minutes and try again."
  }

  def show
    load_account_context
  end

  def update
    case params[:intent].to_s
    when "password"
      update_password
    else
      update_profile
    end
  end

  def revoke_other_sessions
    revoked = current_user.sessions.where.not(id: Current.session&.id).destroy_all.size
    redirect_to account_path, notice: "Signed out #{revoked} other browser #{"session".pluralize(revoked)}."
  end

  def destroy
    unless current_user.authenticate(params[:current_password].to_s)
      load_account_context
      @delete_error = "Please enter your current password to confirm permanent account deletion."
      return render :show, status: :unprocessable_entity
    end

    remove_contributions = ActiveModel::Type::Boolean.new.cast(params[:remove_atlas_contributions])
    user = current_user

    purge_user_photo_blobs(user)

    User.transaction do
      if remove_contributions
        retract_user_atlas_contributions!(user)
      end
      terminate_session
      user.destroy!
    end

    redirect_to root_path, notice: "Your studio account and private sample records have been deleted."
  end

  private

  def load_account_context
    @user = current_user
    @active_sessions_count = @user.sessions.count
    @active_tokens_count = @user.api_tokens.active.count
    @sample_count = @user.user_samples.count
    @contributed_assays = ReferenceAssay
      .where(promoted_by_user_id: @user.id)
      .order(updated_at: :desc, id: :desc)
  end

  def update_profile
    permitted = params.fetch(:user, {}).permit(:name, :email)
    new_email = permitted[:email].to_s.strip.downcase
    email_changing = new_email.present? && new_email != current_user.email

    if email_changing && !current_user.authenticate(params[:current_password].to_s)
      load_account_context
      @profile_error = "Please enter your current password to change your account email address."
      @user.assign_attributes(name: permitted[:name], email: permitted[:email])
      return render :show, status: :unprocessable_entity
    end

    current_user.assign_attributes(name: permitted[:name])
    current_user.email = permitted[:email] if permitted.key?(:email)

    if current_user.save
      redirect_to account_path, notice: "Studio account profile updated."
    else
      load_account_context
      @profile_error = current_user.errors.full_messages.to_sentence
      render :show, status: :unprocessable_entity
    end
  end

  def update_password
    unless current_user.authenticate(params[:current_password].to_s)
      load_account_context
      @password_error = "Current password is incorrect."
      return render :show, status: :unprocessable_entity
    end

    pw_params = params.fetch(:user, {}).permit(:password, :password_confirmation)
    if pw_params[:password].to_s.blank?
      load_account_context
      @password_error = "New password can't be blank."
      return render :show, status: :unprocessable_entity
    end

    if current_user.update(pw_params)
      revoked = current_user.sessions.where.not(id: Current.session&.id).destroy_all.size
      suffix = revoked.positive? ? " Signed out #{revoked} other #{"session".pluralize(revoked)}." : ""
      redirect_to account_path, notice: "Password updated successfully.#{suffix}"
    else
      load_account_context
      @password_error = current_user.errors.full_messages.to_sentence
      render :show, status: :unprocessable_entity
    end
  end

  def purge_user_photo_blobs(user)
    user.user_samples.includes(:outcrop_photos_attachments, field_observations: %i[raw_tile_photo_attachment fired_tile_photo_attachment]).find_each do |sample|
      sample.outcrop_photos.each(&:purge_later)
      sample.field_observations.each do |obs|
        obs.raw_tile_photo.purge_later if obs.raw_tile_photo.attached?
        obs.fired_tile_photo.purge_later if obs.fired_tile_photo.attached?
      end
    end
  end

  def retract_user_atlas_contributions!(user)
    assay_ids = ReferenceAssay.community_contributed.where(promoted_by_user_id: user.id).pluck(:id)
    return if assay_ids.empty?

    AssayResult.where(reference_assay_id: assay_ids).update_all(
      reference_assay_id: nil,
      promoted_to_reference: false,
      updated_at: Time.current
    )
    ReferenceAssay.where(id: assay_ids).destroy_all
  end
end
