# frozen_string_literal: true

module Area
  # Fetches strictly factual regional background for the "Find in my area" flow:
  # mapped geologic polygon, regional soil profile (when searching for clay/soil),
  # published historical geochemical samples (with observed variability ranges), and
  # documented mineral occurrences / historic quarries. Never predicts sample chemistry.
  class RegionalOverviewService
    Result = Struct.new(
      :lat,
      :lng,
      :geologic_unit,
      :soil_profile,
      :reference_assays,
      :reference_radius_km,
      :variability_summary,
      :variability_rock_types,
      :variability_excluded_sio2_count,
      :mineral_occurrences,
      :occurrence_radius_km,
      keyword_init: true
    )

    PRIMARY_RADIUS_METERS = 100_000
    EXPANDED_RADIUS_METERS = 250_000
    MAX_RECORDS = 15

    def self.call(lat:, lng:, include_soil: true, material_category: nil)
      new(lat: lat, lng: lng, include_soil: include_soil, material_category: material_category).call
    end

    def initialize(lat:, lng:, include_soil: true, material_category: nil)
      @lat = Float(lat)
      @lng = Float(lng)
      @include_soil = !!include_soil
      @material_category = material_category.presence || (@include_soil ? "wild_clay" : "crushed_rock")
    end

    def call
      geologic_unit = lookup_geologic_unit
      soil_profile = @include_soil ? lookup_soil_profile : nil
      assays, assay_radius_km = lookup_reference_assays
      occurrences, occ_radius_km = lookup_mineral_occurrences
      variability, rock_types, excluded_sio2_count = compute_variability_summary(assays)

      Result.new(
        lat: @lat,
        lng: @lng,
        geologic_unit: geologic_unit,
        soil_profile: soil_profile,
        reference_assays: assays,
        reference_radius_km: assay_radius_km,
        variability_summary: variability,
        variability_rock_types: rock_types,
        variability_excluded_sio2_count: excluded_sio2_count,
        mineral_occurrences: occurrences,
        occurrence_radius_km: occ_radius_km
      )
    end

    private

    def lookup_geologic_unit
      cached = GeologicUnit.best_covering_for(@lat, @lng, material_category: @material_category)
      return cached if cached.present? && !%w[small tiny].include?(cached.map_scale.to_s.downcase)

      unit = Clients::MacrostratClient.lookup(lat: @lat, lng: @lng, material_category: @material_category)
      if (unit.nil? || %w[small tiny].include?(unit.map_scale.to_s.downcase)) &&
          defined?(Clients::InternationalGeologyClient) &&
          Clients::InternationalGeologyClient.supported_coordinates?(@lat, @lng)
        intl = Clients::InternationalGeologyClient.lookup(
          lat: @lat,
          lng: @lng,
          material_category: @material_category
        )
        unit = intl if intl.present?
      end
      unit || cached
    rescue StandardError => e
      Rails.logger.warn("[Area::RegionalOverviewService] Geologic lookup skipped (#{e.class}): #{e.message}")
      cached
    end

    def lookup_soil_profile
      cached = SoilProfile.within_radius(@lat, @lng, 250).ordered_by_distance(@lat, @lng).first
      return cached if cached.present?

      profile = if Locations::Directory.us_coordinates?(@lat, @lng) && defined?(Clients::UsdaSsurgoClient)
        Clients::UsdaSsurgoClient.lookup(lat: @lat, lng: @lng)
      end
      profile ||= Clients::IsricSoilgridsClient.lookup(lat: @lat, lng: @lng) if defined?(Clients::IsricSoilgridsClient)
      profile
    rescue StandardError => e
      Rails.logger.warn("[Area::RegionalOverviewService] Soil lookup skipped (#{e.class}): #{e.message}")
      nil
    end

    def lookup_reference_assays
      base = ReferenceAssay.publicly_visible.where.not(location: nil)
      records = base.within_radius(@lat, @lng, PRIMARY_RADIUS_METERS)
        .with_distance_from(@lat, @lng)
        .ordered_by_distance(@lat, @lng)
        .limit(MAX_RECORDS)
        .to_a
      return [ records, 100 ] if records.any?

      expanded = base.within_radius(@lat, @lng, EXPANDED_RADIUS_METERS)
        .with_distance_from(@lat, @lng)
        .ordered_by_distance(@lat, @lng)
        .limit(MAX_RECORDS)
        .to_a
      [ expanded, 250 ]
    end

    def lookup_mineral_occurrences
      base = MineralOccurrence.where.not(location: nil)
      records = base.within_radius(@lat, @lng, PRIMARY_RADIUS_METERS)
        .with_distance_from(@lat, @lng)
        .ordered_by_distance(@lat, @lng)
        .limit(MAX_RECORDS)
        .to_a
      return [ records, 100 ] if records.any?

      expanded = base.within_radius(@lat, @lng, EXPANDED_RADIUS_METERS)
        .with_distance_from(@lat, @lng)
        .ordered_by_distance(@lat, @lng)
        .limit(MAX_RECORDS)
        .to_a
      [ expanded, 250 ]
    end

    def compute_variability_summary(assays)
      return [ nil, [], 0 ] if assays.size < 2

      excluded_sio2_count = assays.count(&:sio2_reconstructed?)
      rock_types = assays.filter_map { |a| a.rock_type.presence&.tr("_", " ") }.uniq.first(6)

      spread = %w[SiO2 Al2O3 Fe2O3 CaO].each_with_object({}) do |oxide, acc|
        eligible = oxide == "SiO2" ? assays.reject(&:sio2_reconstructed?) : assays
        vals = eligible.filter_map { |a| a.oxide_value(oxide) }.select(&:positive?)
        next if vals.size < 2

        acc[oxide] = { min: vals.min.round(1), max: vals.max.round(1) }
      end.presence

      [ spread, rock_types, excluded_sio2_count ]
    end
  end
end
