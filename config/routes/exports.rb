# frozen_string_literal: true

get "/samples/:id/export/glazecalc", to: "sample_exports#glazecalc", as: :sample_glazecalc_export
get "/samples/:id/export/glaze_vault", to: "sample_exports#glaze_vault", as: :sample_glaze_vault_export
get "/samples/:id/export/insight_xml", to: "sample_exports#insight_xml", as: :sample_insight_xml_export
get "/samples/:id/export/geojson", to: "sample_exports#geojson", as: :sample_geojson_export
get "/samples/:id/export/citations", to: "sample_exports#citations", as: :sample_citations_export
get "/samples/:id/export/csv", to: "sample_exports#csv", as: :sample_csv_export

namespace :api, defaults: { format: :json } do
  namespace :v1 do
    resources :materials, only: %i[index show]
  end
end
