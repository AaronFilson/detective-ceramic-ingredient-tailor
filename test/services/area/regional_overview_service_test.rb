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

    test "returns cached InternationalGeologyClient small-scale unit without external HTTP calls" do
      GeologicUnit.create!(
        macrostrat_id: Clients::InternationalGeologyClient::NAMESPACED_ID_BASE + 1234,
        name: "BGS Superficial Clay",
        age: "Quaternary",
        map_scale: "small",
        lithology: { "major" => [ "clay" ], "provider_code" => "bgs_uk", "provider_label" => "BGS United Kingdom" },
        boundary: "POLYGON((-2.3 52.9, -2.0 52.9, -2.0 53.1, -2.3 53.1, -2.3 52.9))"
      )

      stub = stub_request(:any, /macrostrat\.org|bgs\.ac\.uk|soilgrids/)
      result = RegionalOverviewService.call(lat: 53.0027, lng: -2.1794, include_soil: false, material_category: "wild_clay")

      assert_equal "BGS Superficial Clay", result.geologic_unit.name
      assert_not_requested stub
    end

    test "partitions assays and occurrences by target and computes variability strictly on matched target" do
      stub_request(:any, /macrostrat\.org|sdmdataaccess|soilgrids/).to_return(status: 404, body: "{}")

      ReferenceAssay.create!(
        source: "usgs_ngdb",
        external_id: "CLAY-1",
        rock_type: "alluvial_clay",
        latitude: 45.51,
        longitude: -122.67,
        oxides: { "SiO2" => 58.0, "Al2O3" => 21.0, "Fe2O3" => 6.0, "CaO" => 1.2 }
      )
      ReferenceAssay.create!(
        source: "usgs_ngdb",
        external_id: "CLAY-2",
        rock_type: "kaolin",
        latitude: 45.52,
        longitude: -122.66,
        oxides: { "SiO2" => 52.0, "Al2O3" => 29.0, "Fe2O3" => 1.5, "CaO" => 0.4 }
      )
      ReferenceAssay.create!(
        source: "usgs_ngdb",
        external_id: "BASALT-1",
        rock_type: "basalt",
        latitude: 45.53,
        longitude: -122.65,
        oxides: { "SiO2" => 48.0, "Al2O3" => 13.5, "Fe2O3" => 13.0, "CaO" => 9.8 }
      )

      MineralOccurrence.create!(
        source: "usgs_mrds",
        external_id: "OCC-CLAY",
        name: "Willamette Clay Pit",
        commodities: [ "Clay" ],
        latitude: 45.50,
        longitude: -122.65
      )
      MineralOccurrence.create!(
        source: "usgs_mrds",
        external_id: "OCC-BASALT",
        name: "Columbia Basalt Quarry",
        commodities: [ "Basalt" ],
        latitude: 45.50,
        longitude: -122.64
      )

      result = RegionalOverviewService.call(lat: 45.5152, lng: -122.6784, include_soil: false, target: "clay_for_pottery")

      assert_equal %w[CLAY-1 CLAY-2], result.reference_assays.map(&:external_id).sort
      assert_equal [ "BASALT-1" ], result.other_reference_assays.map(&:external_id)
      assert_equal({ min: 52.0, max: 58.0 }, result.variability_summary["SiO2"])
      assert_equal [ "OCC-CLAY" ], result.mineral_occurrences.map(&:external_id)
      assert_equal [ "OCC-BASALT" ], result.other_mineral_occurrences.map(&:external_id)
    end

    test "finds matching clay occurrence beyond 30 closer non-matching sites and expands to 250 km when 100 km has only non-matching records" do
      stub_request(:any, /macrostrat\.org|sdmdataaccess|soilgrids/).to_return(status: 404, body: "{}")

      # 32 closer basalt prospects (~1–3 km) ahead of 1 clay pit (~10 km)
      32.times do |i|
        MineralOccurrence.create!(
          source: "usgs_mrds",
          external_id: "BASALT-NEAR-#{i}",
          name: "Basalt Prospect #{i}",
          commodities: [ "Basalt" ],
          latitude: 45.5152 + (i * 0.0005),
          longitude: -122.6784
        )
      end
      MineralOccurrence.create!(
        source: "usgs_mrds",
        external_id: "CLAY-FAR-IN-50",
        name: "Tualatin Clay Pit",
        commodities: [ "Clay" ],
        latitude: 45.42,
        longitude: -122.70
      )

      # Non-matching basalt assay inside 100 km (~1 km), matching clay assay at ~150 km
      ReferenceAssay.create!(
        source: "usgs_ngdb",
        external_id: "NEAR-BASALT",
        rock_type: "basalt",
        latitude: 45.52,
        longitude: -122.68,
        oxides: { "SiO2" => 49.0, "Al2O3" => 14.0, "Fe2O3" => 12.0, "CaO" => 9.5 }
      )
      ReferenceAssay.create!(
        source: "usgs_ngdb",
        external_id: "EXPANDED-CLAY",
        rock_type: "alluvial_clay",
        latitude: 44.16,
        longitude: -122.68,
        oxides: { "SiO2" => 59.0, "Al2O3" => 22.0, "Fe2O3" => 5.5, "CaO" => 1.0 }
      )

      result = RegionalOverviewService.call(lat: 45.5152, lng: -122.6784, include_soil: false, target: "clay_for_pottery")

      assert_equal [ "CLAY-FAR-IN-50" ], result.mineral_occurrences.map(&:external_id)
      assert_equal 15, result.other_mineral_occurrences.size
      assert_equal [ "EXPANDED-CLAY" ], result.reference_assays.map(&:external_id)
      assert_equal 250, result.reference_radius_km
    end
  end
end
