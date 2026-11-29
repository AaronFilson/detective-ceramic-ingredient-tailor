# frozen_string_literal: true

class FluvialCatchmentLookupJob < ApplicationJob
  queue_as :default

  def perform(user_sample_id)
    sample = UserSample.find_by(id: user_sample_id)
    return nil if sample.nil?
    return nil unless Clients::UsgsNldiClient.eligible_alluvial_sample?(sample)

    basin = Clients::UsgsNldiClient.lookup(lat: sample.latitude, lng: sample.longitude)
    return nil if basin.nil? || basin.boundary.nil?

    sample.update!(
      upstream_catchment: basin.boundary,
      catchment_metadata: basin.metadata
    )

    if defined?(Inference::SampleEstimatorService) && sample.latest_verified_lab_assay.nil?
      Inference::SampleEstimatorService.call(sample)
    end

    basin
  end
end
