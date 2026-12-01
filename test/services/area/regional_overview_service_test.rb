# frozen_string_literal: true

require "test_helper"

module Area
  class RegionalOverviewServiceTest < ActiveSupport::TestCase
    setup do
      WebMock.reset!
      ReferenceAssay.delete_all
      MineralOccurrence.delete_all
      GeologicUnit.delete_all
      SoilProfile.delete_all
    end

    test "returns cached unit, soil, variability excluding reconstructed DS-801 SiO2, and occurrences" do
      GeologicUnit.create!(
        macrostrat_id: 9001,
        name: "Troutdale Formation",
        age: "Miocene–Pliocene",
        map_scale: "medium",
        lithology: { "major" => [ "siltstone", "basalt" ] },
        boundary: "POLYGON((-122.8 45.4, -122.5 45.4, -122.5 45.6, -122.8 45.6, -122.8 45.4))"
      )

      SoilProfile.create!(
        mukey: "OR-001",
        component_name: "Jory Silty Clay Loam",
        max_clay_pct: 42.0,
        max_caco3_pct: 0.0,
        latitude: 45.5152,
        longitude: -122.6784,
        horizons: [ { "hzname" => "Bt1", "top_cm" => 25, "bottom_cm" => 80, "clay_pct" => 42.0 } ]
      )

      ReferenceAssay.create!(
        source: "usgs_ngdb",
        external_id: "PDX-1",
        rock_type: "alluvial_clay",
        latitude: 45.52,
        longitude: -122.67,
        oxides: { "SiO2" => 56.2, "Al2O3" => 19.4, "Fe2O3" => 7.1, "CaO" => 1.8 }
      )
      ReferenceAssay.create!(
        source: "usgs_ngdb",
        external_id: "PDX-2",
        rock_type: "basalt",
        latitude: 45.54,
        longitude: -122.60,
        oxides: { "SiO2" => 50.8, "Al2O3" => 14.1, "Fe2O3" => 12.6, "CaO" => 8.9 }
      )
      ReferenceAssay.create!(
        source: "usgs_ds801",
        external_id: "DS801-1",
        rock_type: "c_horizon_soil",
        latitude: 45.53,
        longitude: -122.64,
        oxides: { "SiO2" => 79.9, "Al2O3" => 12.0, "Fe2O3" => 4.2, "CaO" => 1.1 },
        raw_metadata: { "sio2_estimated" => true }
      )

      MineralOccurrence.create!(
        source: "usgs_mrds",
        external_id: "MRDS-PDX-1",
        name: "Willamette Brick Clay Pit",
        commodities: [ "Clay" ],
        latitude: 45.50,
        longitude: -122.65
      )

      result = RegionalOverviewService.call(lat: 45.5152, lng: -122.6784, include_soil: true, material_category: "wild_clay")

      assert_equal "Troutdale Formation", result.geologic_unit.name
      assert_equal "Jory Silty Clay Loam", result.soil_profile.component_name
      assert_equal 3, result.reference_assays.size
      assert_equal({ min: 50.8, max: 56.2 }, result.variability_summary["SiO2"])
      assert_equal 1, result.variability_excluded_sio2_count
      assert_equal({ min: 1.1, max: 8.9 }, result.variability_summary["CaO"])
      assert_equal 1, result.mineral_occurrences.size
    end

    test "degrades cleanly when external map and soil services fail" do
      stub_request(:any, /macrostrat\.org|sdmdataaccess|soilgrids/).to_timeout

      result = RegionalOverviewService.call(lat: 45.5152, lng: -122.6784, include_soil: true)
      assert_nil result.geologic_unit
      assert_nil result.soil_profile
      assert_equal [], result.reference_assays
      assert_equal [], result.mineral_occurrences
    end
  end
end
