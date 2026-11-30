# frozen_string_literal: true

class AtlasController < ApplicationController
  SCOPES = %w[all community xrd mine].freeze
  PRIVACY_FILTERS = %w[all exact fuzzed_2km].freeze
  MAX_RESULTS = 120

  before_action :require_authentication, only: %i[flag retract]

  rate_limit to: 15, within: 5.minutes, only: %i[flag fork], with: -> {
    redirect_to atlas_path, alert: "Too many atlas requests. Please wait a moment and try again."
  }

  def index
    @scope_filter = SCOPES.include?(params[:scope].to_s) ? params[:scope].to_s : "all"
    @scope_filter = "all" if @scope_filter == "mine" && !authenticated?
    @source_filter = params[:source].to_s.strip.presence
    @privacy_filter = PRIVACY_FILTERS.include?(params[:privacy].to_s) ? params[:privacy].to_s : "all"
    @query = params[:q].to_s.strip

    visible = ReferenceAssay.publicly_visible
    @stats = {
      total: visible.count,
      community: visible.community_contributed.count,
      authoritative: visible.authoritative_reference.count,
      rock_types: visible.where.not(rock_type: [ nil, "" ]).distinct.count(:rock_type)
    }
    @available_sources = visible.distinct.order(:source).pluck(:source)

    filtered = apply_filters(visible)
    @assays = filtered.order(updated_at: :desc, id: :desc).limit(MAX_RESULTS)
    @map_markers = build_map_markers(@assays)
  end

  def flag
    @assay = ReferenceAssay.publicly_visible.find(params[:id])
    unless @assay.community_contributed?
      return redirect_to atlas_path, alert: "Only community-contributed assays can be flagged for moderation."
    end

    reason = params[:reason].to_s.strip.truncate(300).presence || "Community review requested"
    @assay.update!(
      moderation_status: :flagged,
      flagged_count: @assay.flagged_count.to_i + 1,
      flagged_reason: reason,
      flagged_at: Time.current,
      flagged_by_user: current_user
    )

    redirect_to atlas_path(scope: params[:scope].presence),
      notice: "Assay \"#{@assay.display_title}\" has been flagged for moderator review."
  end

  def fork
    @assay = ReferenceAssay.publicly_visible.find(params[:id])
    sample = UserSample.new(
      title: "#{@assay.display_title} (Atlas Copy)",
      material_category: infer_material_category(@assay.rock_type),
      notes: build_fork_notes(@assay)
    )
    assign_sample_ownership(sample)

    if @assay.latitude.present? && @assay.longitude.present?
      precision = @assay.fuzzed_coordinates? ? 4 : 5
      sample.latitude = @assay.latitude.round(precision)
      sample.longitude = @assay.longitude.round(precision)
      sample.geologic_unit = GeologicUnit.best_covering_for(
        sample.latitude,
        sample.longitude,
        material_category: sample.material_category
      )
    end

    minor_oxides = @assay.minor_oxides.is_a?(Hash) ? @assay.minor_oxides : {}
    non_vol_minor = minor_oxides.transform_keys(&:to_s).slice(*Chemistry::UmfCalculator::MINOR_FIRED_OXIDES).values.sum(&:to_f)
    target_sum = non_vol_minor >= 0.5 ? (100.0 - non_vol_minor).clamp(10.0, 100.0) : 100.0
    normalized_oxides = CeramicOxides.normalize(@assay.oxides, target_sum: target_sum) || CeramicOxides::KEYS.index_with { 0.0 }
    trace_ppm = @assay.trace_elements_ppm.is_a?(Hash) ? @assay.trace_elements_ppm : {}
    umf = Chemistry::UmfCalculator.call(normalized_oxides, minor_oxides: minor_oxides)

    fork_log = [
      "Imported from DCI Tailor Spatial Atlas (#{source_badge_label(@assay.source)}, ReferenceAssay ##{@assay.id}).",
      (@assay.fuzzed_coordinates? ? "Coordinates reflect ~2 km privacy-fuzzed regional dig zone." : "Coordinates reflect published reference location.")
    ]
    if @assay.raw_metadata.is_a?(Hash) && @assay.raw_metadata["sio2_estimated"] == true
      fork_log << "Note: Reference SiO2 was stoichiometrically reconstructed from quantitative Rietveld XRD mineralogy and oxide mass balance (4-acid digestion omits Si)."
    end

    UserSample.transaction do
      sample.save!
      sample.assay_results.create!(
        source_type: icpms_reference_assay?(@assay) ? :verified_lab_icpms : :verified_lab_xrf,
        oxides: normalized_oxides,
        minor_oxides: minor_oxides,
        trace_elements_ppm: trace_ppm,
        umf_formula: umf,
        confidence_score: @assay.community_contributed? ? 0.95 : 0.92,
        promoted_to_reference: false,
        reasoning_log: fork_log
      )
    end

    redirect_to sample_path(sample),
      notice: "Imported \"#{@assay.display_title}\" into your studio workbench."
  end

  def retract
    @assay = ReferenceAssay.community_contributed.find(params[:id])
    unless current_user.admin? || (@assay.promoted_by_user_id.present? && @assay.promoted_by_user_id == current_user.id)
      return render plain: "403 Forbidden", status: :forbidden
    end

    title = @assay.display_title
    ReferenceAssay.transaction do
      AssayResult.where(reference_assay_id: @assay.id).update_all(
        reference_assay_id: nil,
        promoted_to_reference: false,
        updated_at: Time.current
      )
      @assay.destroy!
    end

    redirect_back fallback_location: atlas_path,
      notice: "Removed \"#{title}\" from the Community Spatial Atlas."
  end

  private

  def icpms_reference_assay?(assay)
    return true if %w[community_verified_icpms usgs_ds801].include?(assay.source.to_s)

    meta = assay.raw_metadata.is_a?(Hash) ? assay.raw_metadata : {}
    meta.values_at("analysis_method", "method", "analytical_method").compact.any? { |m| m.to_s.match?(/icp/i) }
  end

  def apply_filters(scope)
    rel = case @scope_filter
    when "community"
      scope.community_contributed
    when "xrd"
      scope.where("xrd_mineralogy <> '{}'::jsonb")
    when "mine"
      scope.where(promoted_by_user_id: current_user.id)
    else
      scope
    end

    rel = rel.where(source: @source_filter) if @source_filter.present?
    rel = rel.where(coordinate_privacy: @privacy_filter) if @privacy_filter != "all"

    if @query.present?
      like = "%#{ActiveRecord::Base.sanitize_sql_like(@query.downcase)}%"
      rel = rel.where(
        "LOWER(COALESCE(reference_assays.rock_type, '')) LIKE :q OR " \
        "REPLACE(LOWER(COALESCE(reference_assays.rock_type, '')), '_', ' ') LIKE :q OR " \
        "LOWER(COALESCE(reference_assays.raw_metadata->>'sample_title', '')) LIKE :q OR " \
        "LOWER(COALESCE(reference_assays.raw_metadata->>'locality', '')) LIKE :q OR " \
        "LOWER(COALESCE(reference_assays.raw_metadata->>'LOCALITY', '')) LIKE :q OR " \
        "LOWER(COALESCE(reference_assays.raw_metadata->>'formation', '')) LIKE :q OR " \
        "LOWER(COALESCE(reference_assays.raw_metadata->>'FORMATION', '')) LIKE :q OR " \
        "LOWER(COALESCE(reference_assays.raw_metadata->>'geologic_unit', '')) LIKE :q OR " \
        "(reference_assays.coordinate_privacy = 'exact' AND LOWER(COALESCE(reference_assays.external_id, '')) LIKE :q)",
        q: like
      )
    end

    rel
  end

  def build_map_markers(assays)
    assays.filter_map do |assay|
      next if assay.latitude.blank? || assay.longitude.blank?

      precision = assay.fuzzed_coordinates? ? 4 : 5
      {
        id: assay.id,
        title: assay.display_title,
        source: assay.source,
        source_label: source_badge_label(assay.source),
        community: assay.community_contributed?,
        fuzzed: assay.fuzzed_coordinates?,
        rock_type: assay.rock_type.to_s.tr("_", " "),
        lat: assay.latitude.round(precision),
        lng: assay.longitude.round(precision),
        sio2: assay.oxide_value("SiO2")&.round(1),
        al2o3: assay.oxide_value("Al2O3")&.round(1),
        fe2o3: assay.oxide_value("Fe2O3")&.round(1),
        loi: assay.oxide_value("LOI")&.round(1)
      }
    end
  end

  def infer_material_category(rock_type)
    rt = rock_type.to_s.downcase
    return :wood_ash if rt.include?("ash")
    return :wild_clay if rt.match?(/clay|shale|mud|silt|kaolin|loess|marl/)
    return :crushed_rock if rt.present?

    :other
  end

  def build_fork_notes(assay)
    parts = [ "Copied from DCI Tailor Spatial Atlas (#{source_badge_label(assay.source)})." ]
    parts << "Rock/Material: #{assay.rock_type.to_s.tr('_', ' ')}" if assay.rock_type.present?
    meta = assay.raw_metadata.is_a?(Hash) ? assay.raw_metadata : {}
    unit = meta["geologic_unit"] || meta["formation"] || meta["FORMATION"]
    parts << "Geologic Unit: #{unit}" if unit.present?
    parts << "IGSN: #{assay.igsn}" if assay.igsn.present?
    parts << "DOI: #{assay.doi}" if assay.doi.present?
    parts << "Citation: #{assay.citation_text}" if assay.citation_text.present?
    parts << "Coordinates fuzzed (~2 km radius) per contributor privacy preference." if assay.fuzzed_coordinates?
    parts.join(" ")
  end

  def source_badge_label(source)
    case source.to_s
    when "community_verified_xrf" then "Community XRF / pXRF"
    when "community_verified_icpms" then "Community ICP-MS"
    when "usgs_ngdb" then "USGS NGDB"
    when "usgs_ds801" then "USGS DS-801 XRD"
    when "foregs_gemas" then "FOREGS / GEMAS Europe"
    when "bgs_uk" then "BGS United Kingdom"
    when "bgr_germany" then "BGR Germany"
    when "brgm_france" then "BRGM France"
    when "dov_belgium" then "DOV Belgium"
    when "gba_austria" then "GeoSphere Austria"
    when "swisstopo_ch" then "swisstopo Switzerland"
    when "gsi_tellus" then "Tellus Ireland / NI"
    when "sgu_sweden" then "SGU Sweden"
    when "gtk_finland" then "GTK Finland"
    when "ngu_norway" then "NGU Norway"
    when "geus_denmark" then "GEUS Denmark"
    when "tno_pdok_nl" then "TNO / PDOK Netherlands"
    when "kigam_korea" then "KIGAM Korea"
    when "ga_ozchem" then "GA OZCHEM Australia"
    when "gns_petlab" then "GNS Petlab NZ"
    when "gsj_japan" then "GSJ AIST Japan"
    when "nrcan_canada" then "NRCan Canada"
    when "cgs_south_africa" then "CGS South Africa"
    when "intl_ceramic_atlas" then "World Ceramic Atlas"
    when "earthchem" then "EarthChem"
    when "georoc" then "GEOROC 2.0"
    when "navdat" then "NAVDAT"
    else source.to_s.tr("_", " ").upcase
    end
  end
  helper_method :source_badge_label
end
