# frozen_string_literal: true

get "atlas", to: "atlas#index", as: :atlas
post "atlas/assays/:id/flag", to: "atlas#flag", as: :flag_atlas_assay
post "atlas/assays/:id/fork", to: "atlas#fork", as: :fork_atlas_assay
delete "atlas/assays/:id/retract", to: "atlas#retract", as: :retract_atlas_assay
