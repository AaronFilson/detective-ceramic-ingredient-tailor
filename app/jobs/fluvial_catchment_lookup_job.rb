# frozen_string_literal: true

class FluvialCatchmentLookupJob < ApplicationJob
  queue_as :default

  def perform(user_sample_id)
    sample = UserSample.find_by(id: user_sample_id)
    return nil if sample.nil?
    return nil unless Clients::UsgsNldiClient.eligible_global_alluvial_sample?(sample)

    lat = sample.latitude.to_f
    lng = sample.longitude.to_f
    basin = if Clients::UsgsNldiClient.us_coordinates?(lat, lng)
      Clients::UsgsNldiClient.lookup(lat: lat, lng: lng)
    elsif defined?(Clients::MeritWatershedClient)
      Clients::MeritWatershedClient.lookup(lat: lat, lng: lng)
    end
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
