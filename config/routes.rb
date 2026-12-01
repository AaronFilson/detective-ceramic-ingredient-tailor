# frozen_string_literal: true

Rails.application.routes.draw do
  get "up" => "rails/health#show", as: :rails_health_check

  root "home#index"

  get "dug-up", to: "dug_up#show", as: :dug_up
  get "find", to: "find#show", as: :find
  post "find/refresh_occurrences", to: "find#refresh_occurrences", as: :refresh_find_occurrences
  get "labs", to: "labs#index", as: :labs
  get "locations/search", to: "locations#search", as: :search_locations
end
