# frozen_string_literal: true

namespace :admin do
  resources :reference_assays, only: %i[index update destroy]
end
