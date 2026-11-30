# frozen_string_literal: true

module Ingestion
  # Seeds curated, literature-authentic international reference assays and mineral
  # occurrences across Canada, UK & Ireland, DACH (Germany, Austria, Switzerland),
  # Australia, New Zealand, South Africa, and Japan.
  class InternationalAtlasSeeder
    ASSAYS_PATH = Rails.root.join("db/seeds/international_reference_assays.csv")
    OCCURRENCES_PATH = Rails.root.join("db/seeds/international_mineral_occurrences.csv")

    Result = Struct.new(:assays, :occurrences, keyword_init: true)

    def self.call(assays_path: ASSAYS_PATH, occurrences_path: OCCURRENCES_PATH)
      assays_result = if File.exist?(assays_path)
        InternationalCsvImporter.new(assays_path).call
      end

      occurrences_result = if File.exist?(occurrences_path)
        MineralOccurrenceSeeder.call(occurrences_path, default_source: "intl_curated_atlas")
      end

      Result.new(assays: assays_result, occurrences: occurrences_result)
    end
  end
end
