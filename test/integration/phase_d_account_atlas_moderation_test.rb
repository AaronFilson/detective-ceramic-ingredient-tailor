# frozen_string_literal: true

require "test_helper"

class PhaseDAccountAtlasModerationTest < ActionDispatch::IntegrationTest
  TINY_PNG = Base64.decode64(
    "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=="
  ).freeze

  SAMPLE_OXIDES = {
    "SiO2" => 61.5,
    "Al2O3" => 18.2,
    "Fe2O3" => 5.4,
    "CaO" => 2.1,
    "MgO" => 1.8,
    "Na2O" => 1.4,
    "K2O" => 2.6,
    "TiO2" => 0.8,
    "P2O5" => 0.15,
    "MnO" => 0.05,
    "LOI" => 6.0
  }.freeze

  test "image_processing 2.2 with ruby-vips generates EXIF-stripped ActiveStorage variant URLs" do
    sample = UserSample.create!(
      title: "Vips Variant Clay",
      material_category: :wild_clay,
      latitude: 47.25,
      longitude: -122.44
    )
    sample.outcrop_photos.attach(
      io: StringIO.new(TINY_PNG),
      filename: "outcrop.png",
      content_type: "image/png"
    )

    photo = sample.outcrop_photos.first
    assert photo.variable?, "Expected PNG attachment to be variable under vips"
    variant = photo.variant(resize_to_limit: [ 400, 400 ], saver: { strip: true }).processed
    assert_not_nil variant
  end

  test "account profile update requires current password only when changing email, and password change revokes other sessions" do
    user = create_user(email: "potter-acct@example.com", password: "initial-password-123", name: "Old Name")
    other_session = user.sessions.create!(ip_address: "10.0.0.5", user_agent: "OtherBrowser")

    get account_path
    assert_redirected_to new_session_path

    post session_path, params: { email: user.email, password: "initial-password-123" }
    assert_redirected_to account_path

    get account_path
    assert_response :success
    assert_includes response.body, "Studio Profile"

    # Display name updates without needing current_password
    patch account_path, params: { intent: "profile", user: { name: "Tacoma Potter", email: user.email } }
    assert_redirected_to account_path
    assert_equal "Tacoma Potter", user.reload.name

    # Email change rejected without current_password
    patch account_path, params: { intent: "profile", user: { name: "Tacoma Potter", email: "new-email@example.com" }, current_password: "" }
    assert_response :unprocessable_entity
    assert_equal "potter-acct@example.com", user.reload.email

    # Email change succeeds with current_password
    patch account_path, params: {
      intent: "profile",
      user: { name: "Tacoma Potter", email: "new-email@example.com" },
      current_password: "initial-password-123"
    }
    assert_redirected_to account_path
    assert_equal "new-email@example.com", user.reload.email

    # Password change revokes other_session while keeping current session active
    assert Session.exists?(other_session.id)
    patch account_path, params: {
      intent: "password",
      current_password: "initial-password-123",
      user: {
        password: "updated-password-456",
        password_confirmation: "updated-password-456"
      }
    }
    assert_redirected_to account_path
    assert_not Session.exists?(other_session.id), "Expected other browser sessions to be revoked on password change"
    assert_equal 1, user.reload.sessions.count
    assert user.authenticate("updated-password-456")
  end

  test "account deletion verifies password and retracts or anonymizes community atlas contributions per user choice" do
    user = create_user(email: "delete-me@example.com", password: "delete-pass-123")
    sample = UserSample.create!(user: user, title: "Private Dig Clay", material_category: :wild_clay, latitude: 47.3, longitude: -122.5)
    sample.outcrop_photos.attach(io: StringIO.new(TINY_PNG), filename: "dig.png", content_type: "image/png")
    contrib = ReferenceAssay.create!(
      source: "community_verified_xrf",
      external_id: "sample-#{sample.id}-verified_lab_xrf",
      rock_type: "clay",
      coordinate_privacy: "fuzzed_2km",
      promoted_by_user: user,
      latitude: 47.31,
      longitude: -122.51,
      oxides: SAMPLE_OXIDES
    )

    post session_path, params: { email: user.email, password: "delete-pass-123" }

    # Wrong password rejected
    delete account_path, params: { current_password: "wrong", remove_atlas_contributions: "1" }
    assert_response :unprocessable_entity
    assert User.exists?(user.id)

    # Confirmed deletion with remove_atlas_contributions=1 removes user, sample, and community contribution
    delete account_path, params: { current_password: "delete-pass-123", remove_atlas_contributions: "1" }
    assert_redirected_to root_path
    assert_not User.exists?(user.id)
    assert_not UserSample.exists?(sample.id)
    assert_not ReferenceAssay.exists?(contrib.id)
  end

  test "spatial atlas explorer preserves fuzzed privacy, imports samples to workbench, and enforces contributor retraction" do
    contributor = create_user(email: "contributor@example.com", password: "password-1234")
    bystander = create_user(email: "bystander@example.com", password: "password-1234")

    fuzzed_assay = ReferenceAssay.create!(
      source: "community_verified_xrf",
      external_id: "sample-9999-secret-id",
      rock_type: "glacial_clay",
      coordinate_privacy: "fuzzed_2km",
      promoted_by_user: contributor,
      latitude: 47.2612,
      longitude: -122.4512,
      oxides: SAMPLE_OXIDES,
      raw_metadata: {
        "sample_title" => "Nisqually Bluff Clay",
        "lab_name" => "WSU GeoAnalytical Lab",
        "coordinate_privacy" => "fuzzed_2km"
      }
    )

    get atlas_path(scope: "community", privacy: "fuzzed_2km")
    assert_response :success
    assert_includes response.body, "Nisqually Bluff Clay"
    assert_includes response.body, "~2 km Fuzzed Dig Site"
    assert_not_includes response.body, "sample-9999-secret-id"
    assert_not_includes response.body, "contributor@example.com"

    # Guest can import an atlas assay into their sandbox workbench
    assert_difference -> { UserSample.count }, 1 do
      post fork_atlas_assay_path(fuzzed_assay)
    end
    forked = UserSample.order(:id).last
    assert_redirected_to sample_path(forked)
    assert_not_nil forked.latest_assay_result

    # Bystander cannot retract contributor's assay
    post session_path, params: { email: bystander.email, password: "password-1234" }
    delete retract_atlas_assay_path(fuzzed_assay)
    assert_response :forbidden
    assert ReferenceAssay.exists?(fuzzed_assay.id)

    # Bystander CAN flag community assay for review (without grief-hiding it immediately)
    post flag_atlas_assay_path(fuzzed_assay), params: { reason: "Suspected duplicate entry" }
    assert_redirected_to atlas_path
    fuzzed_assay.reload
    assert fuzzed_assay.flagged?
    assert_equal 1, fuzzed_assay.flagged_count
    assert_includes ReferenceAssay.publicly_visible, fuzzed_assay

    # Contributor CAN retract their own assay
    delete session_path
    post session_path, params: { email: contributor.email, password: "password-1234" }
    delete retract_atlas_assay_path(fuzzed_assay)
    assert_response :redirect
    assert_not ReferenceAssay.exists?(fuzzed_assay.id)
  end

  test "admin moderation queue enforces admin role, excludes hidden assays from estimator and atlas, and blocks re-promotion bypass" do
    member = create_user(email: "member-mod@example.com", password: "password-1234", role: :member)
    admin = create_user(email: "admin-mod@example.com", password: "password-1234", role: :admin)

    sample = UserSample.create!(
      user: member,
      title: "Suspicious Clay",
      material_category: :wild_clay,
      latitude: 46.1000,
      longitude: -120.1000
    )
    import_res = Lab::VerifiedAssayImporter.call(
      user_sample: sample,
      source_type: :verified_lab_xrf,
      oxides: SAMPLE_OXIDES,
      promote_to_reference: true,
      coordinate_privacy: "exact",
      promoted_by_user: member
    )
    assert import_res.success?
    assay = import_res.reference_assay
    assay.update!(moderation_status: :flagged, flagged_count: 1, flagged_reason: "Outlier check")

    # Non-admin member receives 403 Forbidden on /admin/reference_assays
    post session_path, params: { email: member.email, password: "password-1234" }
    get admin_reference_assays_path
    assert_response :forbidden
    patch admin_reference_assay_path(assay), params: { moderation_action: "approve" }
    assert_response :forbidden

    # Admin can view queue and hide the assay
    delete session_path
    post session_path, params: { email: admin.email, password: "password-1234" }
    get admin_reference_assays_path(filter: "flagged")
    assert_response :success
    assert_includes response.body, "Suspicious Clay"

    patch admin_reference_assay_path(assay), params: { moderation_action: "hide", moderation_notes: "Invalid lab calibration" }
    assert_redirected_to admin_reference_assays_path
    assay.reload
    assert assay.hidden?
    assert_equal admin.id, assay.moderated_by_user_id

    # Hidden assay is excluded from public Atlas and BaselineEstimatorService
    get atlas_path(q: "Suspicious Clay")
    assert_response :success
    assert_select "#atlas-assay-#{assay.id}", count: 0
    assert_includes response.body, "Showing 0 assay(s)"

    nearby_probe = UserSample.new(title: "Nearby Probe", material_category: :wild_clay, latitude: 46.1005, longitude: -120.1005)
    est = Inference::BaselineEstimatorService.call(nearby_probe)
    assert_not_includes est.matched_assay_ids, assay.id

    # Re-submitting the same sample via VerifiedAssayImporter does NOT silently unhide a moderator-hidden assay
    reimport = Lab::VerifiedAssayImporter.call(
      user_sample: sample,
      source_type: :verified_lab_xrf,
      oxides: SAMPLE_OXIDES,
      promote_to_reference: true,
      coordinate_privacy: "exact",
      promoted_by_user: member
    )
    assert reimport.success?
    assert reimport.reference_assay.reload.hidden?, "Expected moderator-hidden assay to stay hidden on re-upload"

    # Admin can re-approve it
    patch admin_reference_assay_path(assay), params: { moderation_action: "approve", moderation_notes: "Verified lab sheet received" }
    assert assay.reload.approved?
    assert_includes ReferenceAssay.publicly_visible, assay
  end

  private

  def create_user(email:, password:, name: "Studio Potter", role: :member)
    user = User.new(email: email, name: name, role: role, password: password, password_confirmation: password)
    user.save!(context: :registration)
    user
  end
end
