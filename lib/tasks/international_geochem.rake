# frozen_string_literal: true

namespace :geochem do
  desc "Seed curated international ceramic reference assays & mineral deposits (CA, UK/IE, DACH, AU, NZ, ZA, JP)"
  task seed_international: :environment do
    result = Ingestion::InternationalAtlasSeeder.call
    if result.assays
      puts "[geochem:seed_international] Reference assays: imported=#{result.assays.imported} " \
           "(created=#{result.assays.created}, updated=#{result.assays.updated}, skipped=#{result.assays.skipped})"
    end
    if result.occurrences
      puts "[geochem:seed_international] Mineral occurrences: imported=#{result.occurrences.imported} " \
           "(created=#{result.occurrences.created}, updated=#{result.occurrences.updated}, skipped=#{result.occurrences.skipped})"
    end
  end

  desc "Import an international geochemical CSV/TSV file (FOREGS/GEMAS, OZCHEM, Petlab, NRCan, GSJ)"
  task :import_international_csv, [ :path, :source ] => :environment do |_t, args|
    abort "Usage: bin/rails 'geochem:import_international_csv[path/to/file.csv,foregs_gemas]'" if args[:path].blank?

    source = args[:source].presence || Ingestion::InternationalCsvImporter::DEFAULT_SOURCE
    result = Ingestion::InternationalCsvImporter.new(args[:path], source: source, bulk: true).call
    puts "[geochem:import_international_csv] source=#{source} imported=#{result.imported} " \
         "(created=#{result.created}, updated=#{result.updated}, skipped=#{result.skipped})"
  end
end
