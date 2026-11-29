# frozen_string_literal: true

get "methodology", to: "methodology#show", as: :methodology
get "methodology/crm_benchmarks", to: "methodology#crm_benchmarks_csv", as: :methodology_crm_benchmarks_csv
post "methodology/import_crm/:key", to: "methodology#import_crm", as: :import_methodology_crm
