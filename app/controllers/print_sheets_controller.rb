# frozen_string_literal: true

class PrintSheetsController < ApplicationController
  BATCH_GRAM_SCALES = [ 100, 500, 1000, 5000 ].freeze

  layout "print"

  def sample
    @sample = scoped_samples
      .includes(:geologic_unit, :soil_profile, :assay_results, :field_observations)
      .find(params[:id])
    @assay_result = @sample.latest_assay_result
    @field_observation = @sample.latest_field_observation
    @hazard_report = Chemistry::HazardScreenerService.call(
      assay_result: @assay_result,
      user_sample: @sample
    )
    if @assay_result.present?
      @weathering = Chemistry::WeatheringIndicesService.call(@assay_result.oxides)
      soil_hz_caco3 = @sample.soil_profile&.clay_rich_horizon&.dig("caco3_pct")
      confirmed_carbonate_free = @field_observation&.vinegar_fizz == "none" ||
        (@field_observation&.vinegar_fizz.blank? && !soil_hz_caco3.nil? && soil_hz_caco3.to_f <= 0.0)
      @normative = Chemistry::NormativeMineralogyService.call(
        @assay_result.oxides,
        material_category: @sample.material_category,
        carbonate_free: confirmed_carbonate_free
      )
      @winkler_data = helpers.winkler_texture_ternary_svg_data(@sample.soil_profile)
      @coe_report = Chemistry::CoeCalculator.call(
        @assay_result.umf_formula,
        oxides: @assay_result.oxides,
        minor_oxides: @assay_result.minor_oxides
      )
      fe2o3_wt = @assay_result.oxides["Fe2O3"].to_f
      if fe2o3_wt >= 1.5
        @reduction_umf = Chemistry::UmfCalculator.call(
          @assay_result.oxides,
          minor_oxides: @assay_result.minor_oxides,
          atmosphere: "reduction"
        )
        @melt_red = Chemistry::MeltPhysicsService.call(
          @assay_result.oxides,
          minor_oxides: @assay_result.minor_oxides,
          atmosphere: "reduction",
          target_cone: "10"
        )
      end
      @melt_ox = Chemistry::MeltPhysicsService.call(
        @assay_result.oxides,
        minor_oxides: @assay_result.minor_oxides,
        atmosphere: "oxidation",
        target_cone: "10"
      )
      @synthetic_twin = Chemistry::SyntheticTwinService.call(
        @assay_result.oxides,
        sample_title: @sample.title
      )
    end
    @tile_stamp = format("DCIT-S%04d", @sample.id)
    @qr_svg = Media::QrSvgGenerator.call(sample_url(@sample))
    @back_path = sample_path(@sample)
  end

  def blend
    @sample_ids = parse_sample_ids(extract_param(:sample_ids))
    @stock_keys = parse_stock_keys(extract_param(:stock_keys))
    @target_cone = normalized_cone_param
    @surface = normalized_surface_param
    @atmosphere = extract_param(:atmosphere).to_s.strip.downcase == "reduction" ? "reduction" : "oxidation"
    @recipe_title = extract_param(:recipe_title).to_s.strip.presence

    selected_samples = resolve_selected_samples(@sample_ids)
    unless selected_samples.size == @sample_ids.size
      raise ActiveRecord::RecordNotFound, "One or more requested samples could not be found."
    end

    verified_sample_ids = selected_samples.map(&:id)
    canonical_blend_params = {
      sample_ids: verified_sample_ids.presence,
      stock_keys: @stock_keys.presence,
      target_cone: @target_cone,
      surface: @surface,
      atmosphere: @atmosphere == "reduction" ? "reduction" : nil,
      recipe_title: @recipe_title&.truncate(80)
    }.compact

    @back_path = blends_path(canonical_blend_params)

    selected = selected_samples + resolve_selected_stock_materials(@stock_keys)
    @blend_result = Chemistry::BlendRecipeBuilder.call(
      samples: selected,
      target_cone: @target_cone,
      surface: @surface,
      atmosphere: @atmosphere
    )

    @recipe_heading = @recipe_title || @blend_result.default_recipe_title
    @batch_scales = BATCH_GRAM_SCALES
    @scaled_batch_rows = build_scaled_batch_rows(@blend_result.optimal)
    @test_cup_candidates = @blend_result.line_blend? ? @blend_result.candidates : @blend_result.top_candidates(12)
    @tile_stamp = build_blend_tile_stamp(verified_sample_ids, @blend_result)
    @qr_svg = Media::QrSvgGenerator.call(blends_url(canonical_blend_params))
  rescue ArgumentError => e
    @error_message = e.message
    render :blend, status: :unprocessable_content
  end

  private

  def resolve_selected_samples(ids)
    return [] if ids.empty?

    by_id = scoped_samples
      .includes(:geologic_unit, :soil_profile, :field_observations, :assay_results)
      .where(id: ids)
      .index_by(&:id)

    ids.filter_map { |id| by_id[id] }
  end

  def resolve_selected_stock_materials(keys)
    return [] if keys.empty?

    keys.filter_map { |key| Chemistry::StockMaterialsCatalog.find(key) }
  end

  def build_scaled_batch_rows(candidate)
    candidate.weights.map do |entry|
      pct = entry[:percentage].to_f
      grams = BATCH_GRAM_SCALES.index_with do |scale_grams|
        ((pct / 100.0) * scale_grams).round(1)
      end

      {
        sample: entry[:sample],
        percentage: entry[:percentage],
        grams: grams
      }
    end
  end

  def build_blend_tile_stamp(sample_ids, blend_result)
    lead_code = sample_ids.any? ? format("S%04d", sample_ids.first) : "STK"
    mode_code = blend_result.line_blend? ? "LB" : "TX"
    "DCIT-#{mode_code}-#{lead_code}-C#{blend_result.target_cone}"
  end

  def parse_sample_ids(raw)
    Array(raw)
      .flatten
      .reject(&:blank?)
      .map(&:to_i)
      .select(&:positive?)
      .uniq
  end

  def parse_stock_keys(raw)
    Array(raw)
      .flatten
      .map { |val| val.to_s.strip.downcase.delete_prefix("stock:") }
      .reject(&:blank?)
      .select { |key| Chemistry::StockMaterialsCatalog.find(key).present? }
      .uniq
  end

  def normalized_cone_param
    raw = extract_param(:target_cone).to_s.strip
    return raw if %w[6 10].include?(raw)

    current_studio_setting.blend_target_cone
  end

  def normalized_surface_param
    raw = extract_param(:surface).to_s.strip.downcase
    return raw if %w[gloss matte].include?(raw)

    current_studio_setting.default_blend_surface
  end

  def extract_param(key)
    params[key].presence || params.dig(:blend, key).presence
  end
end
