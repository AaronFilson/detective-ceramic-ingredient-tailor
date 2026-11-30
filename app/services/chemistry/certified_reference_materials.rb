# frozen_string_literal: true

module Chemistry
  # Published USGS & NIST Certified Reference Materials (CRMs) with certified/recommended
  # whole-rock major oxide wt%, minor oxides, trace elements (ppm), locality coordinates,
  # and literature provenance for live verification of DCI Tailor's petrological,
  # normative, Seger UMF, thermal expansion (COE), and melt-physics engines.
  module CertifiedReferenceMaterials
    CRM = Struct.new(
      :key,
      :code,
      :name,
      :agency,
      :locality,
      :latitude,
      :longitude,
      :material_category,
      :citation,
      :doi_or_url,
      :oxides,
      :minor_oxides,
      :trace_elements_ppm,
      :petrological_note,
      :mineral_separate,
      keyword_init: true
    )

    Evaluation = Struct.new(
      :crm,
      :qa_check,
      :normalized_oxides,
      :weathering,
      :normative,
      :umf_oxidation,
      :umf_reduction,
      :coe_report,
      :melt_oxidation,
      :melt_reduction,
      :hazard_report,
      keyword_init: true
    )

    CATALOG = [
      CRM.new(
        key: "usgs_bhvo_2",
        code: "USGS BHVO-2",
        name: "Hawaiian Volcanic Observatory Basalt",
        agency: "USGS",
        locality: "Halemaʻumaʻu 1919 Pāhoehoe Flow, Kīlauea, Hawaiʻi",
        latitude: 19.4055,
        longitude: -155.2834,
        material_category: "crushed_rock",
        citation: "Wilson, S. A. (1997), USGS Open-File Certificate of Analysis BHVO-2; Jochum et al. (2016) GeoReM",
        doi_or_url: "https://doi.org/10.1111/ggr.12094",
        oxides: {
          "SiO2" => 49.90, "Al2O3" => 13.50, "Fe2O3" => 12.30, "CaO" => 11.40,
          "MgO" => 7.23, "Na2O" => 2.22, "K2O" => 0.52, "TiO2" => 2.73,
          "P2O5" => 0.27, "MnO" => 0.17, "LOI" => 0.00
        }.freeze,
        minor_oxides: {}.freeze,
        trace_elements_ppm: {
          "Sr" => 389.0, "V" => 317.0, "Cr" => 280.0, "Zr" => 172.0,
          "Ba" => 130.0, "Ni" => 119.0, "Cu" => 127.0, "Zn" => 103.0, "Rb" => 9.8
        }.freeze,
        petrological_note: "Archetypal ocean-island tholeiitic basalt (<52 wt% SiO₂) plotting squarely in Subalkaline Basalt (B) with fluid Cone 10 melt viscosity (~1.3 log₁₀ Pa·s)."
      ).freeze,

      CRM.new(
        key: "usgs_bcr_2",
        code: "USGS BCR-2",
        name: "Columbia River Basalt (Bridal Veil Flow)",
        agency: "USGS",
        locality: "Bridal Veil Flow Quarry, Columbia River Gorge, Oregon",
        latitude: 45.5539,
        longitude: -122.1825,
        material_category: "crushed_rock",
        citation: "Wilson, S. A. (1997), USGS Certificate of Analysis BCR-2; Jochum et al. (2016) GeoReM",
        doi_or_url: "https://doi.org/10.1111/ggr.12094",
        oxides: {
          "SiO2" => 54.10, "Al2O3" => 13.50, "Fe2O3" => 13.80, "CaO" => 7.12,
          "MgO" => 3.59, "Na2O" => 3.16, "K2O" => 1.79, "TiO2" => 2.26,
          "P2O5" => 0.35, "MnO" => 0.20, "LOI" => 0.00
        }.freeze,
        minor_oxides: {}.freeze,
        trace_elements_ppm: {
          "Ba" => 683.0, "V" => 416.0, "Sr" => 340.0, "Zr" => 184.0,
          "Zn" => 127.0, "Rb" => 46.9, "Ce" => 53.0, "Th" => 5.7, "U" => 1.69
        }.freeze,
        petrological_note: "Evolved Grande Ronde flood basalt (54.1% SiO₂ > 52.0% IUGS boundary): classic petrology benchmark plotting in Subalkaline Basaltic Andesite (O1) with quartz-hypersthene CIPW norm; prime PNW single-rock tenmoku/iron glaze."
      ).freeze,

      CRM.new(
        key: "usgs_agv_2",
        code: "USGS AGV-2",
        name: "Guano Valley Andesite (Trachyandesite)",
        agency: "USGS",
        locality: "Guano Valley Rim, Lake County, SE Oregon",
        latitude: 42.3920,
        longitude: -119.5320,
        material_category: "crushed_rock",
        citation: "Wilson, S. A. (1998), USGS Certificate of Analysis AGV-2; Flanagan (1967) GCA 31:289",
        doi_or_url: "https://doi.org/10.1111/ggr.12094",
        oxides: {
          "SiO2" => 59.30, "Al2O3" => 16.91, "Fe2O3" => 6.69, "CaO" => 5.20,
          "MgO" => 1.79, "Na2O" => 4.19, "K2O" => 2.88, "TiO2" => 1.05,
          "P2O5" => 0.48, "MnO" => 0.10, "LOI" => 1.40
        }.freeze,
        minor_oxides: { "BaO" => 0.13, "SrO" => 0.08 }.freeze,
        trace_elements_ppm: {
          "Ba" => 1140.0, "Sr" => 658.0, "Zr" => 230.0, "V" => 120.0,
          "Zn" => 86.0, "Rb" => 68.6, "Ce" => 68.0, "Th" => 6.1
        }.freeze,
        petrological_note: "Named petrographically by Flanagan (1967) prior to Le Bas et al. (1986); volatile-free Na₂O+K₂O = 7.17% at 60.15% SiO₂ crosses the 6.48% O2/S3 line into Subalkaline Trachyandesite (S3)."
      ).freeze,

      CRM.new(
        key: "usgs_gsp_2",
        code: "USGS GSP-2",
        name: "Silver Plume Granodiorite",
        agency: "USGS",
        locality: "Silver Plume Quarry, Clear Creek County, Colorado",
        latitude: 39.6961,
        longitude: -105.7272,
        material_category: "crushed_rock",
        citation: "Wilson, S. A. (1998), USGS Certificate of Analysis GSP-2",
        doi_or_url: "https://doi.org/10.1111/ggr.12094",
        oxides: {
          "SiO2" => 66.60, "Al2O3" => 14.90, "Fe2O3" => 4.90, "CaO" => 2.10,
          "MgO" => 0.96, "Na2O" => 2.78, "K2O" => 5.38, "TiO2" => 0.66,
          "P2O5" => 0.29, "MnO" => 0.04, "LOI" => 1.39
        }.freeze,
        minor_oxides: { "BaO" => 0.15 }.freeze,
        trace_elements_ppm: {
          "Ba" => 1340.0, "Zr" => 550.0, "Ce" => 410.0, "Rb" => 245.0,
          "Sr" => 240.0, "Th" => 105.0, "Pb" => 42.0, "U" => 2.4
        }.freeze,
        petrological_note: "Proterozoic high-K calc-alkaline granitoid (CIA = 52.4 ≈ Upper Continental Crust 52.8; 5.38% K₂O shifts anhydrous alkalis just across the Le Bas O3/T Quartz Monzonite boundary); monazite Th = 105 ppm triggers NORM screening."
      ).freeze,

      CRM.new(
        key: "usgs_rgm_2",
        code: "USGS RGM-2",
        name: "Glass Mountain Rhyolite Obsidian",
        agency: "USGS",
        locality: "Glass Mountain Flow, Medicine Lake Highland, Siskiyou Co., CA",
        latitude: 41.6033,
        longitude: -121.5036,
        material_category: "crushed_rock",
        citation: "Wilson, S. A. (2009), USGS Certificate of Analysis RGM-2",
        doi_or_url: "https://doi.org/10.1111/ggr.12094",
        oxides: {
          "SiO2" => 73.40, "Al2O3" => 14.00, "Fe2O3" => 1.86, "CaO" => 1.23,
          "MgO" => 0.28, "Na2O" => 4.14, "K2O" => 4.35, "TiO2" => 0.25,
          "P2O5" => 0.05, "MnO" => 0.04, "LOI" => 0.40
        }.freeze,
        minor_oxides: {}.freeze,
        trace_elements_ppm: {
          "Ba" => 842.0, "Zr" => 222.0, "Rb" => 147.0, "Sr" => 108.0,
          "Li" => 51.0, "Pb" => 20.0, "Th" => 14.5, "U" => 5.6
        }.freeze,
        petrological_note: "Benchmark Subalkaline Rhyolite (R) with strong polymerized tectosilicate network (NBO/T ≈ 0.00, log₁₀ η ≈ 4.39 Pa·s at Cone 10, fragility m ≈ 24.7) requiring CaO/wood-ash RO fluxing."
      ).freeze,

      CRM.new(
        key: "usgs_sgr_1b",
        code: "USGS SGR-1b",
        name: "Green River Dolomitic Oil Shale",
        agency: "USGS",
        locality: "Mahogany Zone, Green River Formation, Piceance Basin, CO",
        latitude: 39.7500,
        longitude: -108.3500,
        material_category: "wild_clay",
        citation: "USGS Certificate of Analysis SGR-1b (Eocene Lacustrine Marlstone)",
        doi_or_url: "https://www.usgs.gov/publications/sgr-1b-geochemical-reference-material-information-sheet",
        oxides: {
          "SiO2" => 28.24, "Al2O3" => 6.52, "Fe2O3" => 3.03, "CaO" => 8.38,
          "MgO" => 4.44, "Na2O" => 2.99, "K2O" => 1.66, "TiO2" => 0.26,
          "P2O5" => 0.33, "MnO" => 0.03, "LOI" => 44.12
        }.freeze,
        minor_oxides: { "SO3" => 3.82 }.freeze,
        trace_elements_ppm: {
          "S" => 15_300.0, "Sr" => 420.0, "Ba" => 290.0, "Li" => 147.0,
          "V" => 128.0, "Rb" => 83.0, "As" => 67.0
        }.freeze,
        petrological_note: "Carbonate-kerogen marlstone validating McLennan (1993) CaO* <= Na₂O cap, normative dolomite reconstruction, and As + S kiln degassing hazard screening."
      ).freeze,

      CRM.new(
        key: "nist_srm_70a",
        code: "NIST SRM 70a",
        name: "Potassium Feldspar (Perthitic Microcline)",
        agency: "NIST",
        locality: "Kingman Pegmatite District, Mohave County, Arizona",
        latitude: 35.2610,
        longitude: -114.0110,
        material_category: "crushed_rock",
        citation: "National Institute of Standards & Technology Certificate SRM 70a (Potassium Feldspar)",
        doi_or_url: "https://tsapps.nist.gov/srmext/certificates/70a.pdf",
        oxides: {
          "SiO2" => 67.10, "Al2O3" => 17.90, "Fe2O3" => 0.075, "CaO" => 0.11,
          "MgO" => 0.00, "Na2O" => 2.55, "K2O" => 11.80, "TiO2" => 0.01,
          "P2O5" => 0.00, "MnO" => 0.00, "LOI" => 0.40
        }.freeze,
        minor_oxides: { "BaO" => 0.02 }.freeze,
        trace_elements_ppm: { "Rb" => 549.0, "Ba" => 179.0 }.freeze,
        mineral_separate: true,
        petrological_note: "Monomineralic pegmatite potash-spar crystal separate (CIA = 51.0 vs stoichiometric feldspar 50.0; UMF 0.99 R₂O : 1.04 Al₂O₃ : 6.63 SiO₂, Si:Al 6.36:1; whole-rock volcanic TAS N/A)."
      ).freeze,

      CRM.new(
        key: "nist_srm_97b",
        code: "NIST SRM 97b",
        name: "Flint Clay (Refractory Kaolinite)",
        agency: "NIST",
        locality: "Clearfield Pennsylvanian Underclay District, Pennsylvania",
        latitude: 41.0180,
        longitude: -78.4390,
        material_category: "wild_clay",
        citation: "National Institute of Standards & Technology Certificate SRM 97b (Flint Clay)",
        doi_or_url: "https://tsapps.nist.gov/srmext/certificates/97b.pdf",
        oxides: {
          "SiO2" => 42.38, "Al2O3" => 39.23, "Fe2O3" => 1.19, "CaO" => 0.035,
          "MgO" => 0.19, "Na2O" => 0.066, "K2O" => 0.62, "TiO2" => 2.39,
          "P2O5" => 0.05, "MnO" => 0.003, "LOI" => 13.34
        }.freeze,
        minor_oxides: { "Li2O" => 0.12 }.freeze,
        trace_elements_ppm: { "Li" => 550.0, "Zr" => 470.0, "Cr" => 228.0, "Ba" => 180.0, "Sr" => 84.0 }.freeze,
        petrological_note: "Extreme leached 1:1 kaolinitic end-member (CIA = 98.1, PIA = 99.7, ICV = 0.13, ~95% normative Kaolinite, Stull Unfused/Refractory, outside GRD08 magmatic liquidus)."
      ).freeze,

      CRM.new(
        key: "nist_srm_679",
        code: "NIST SRM 679",
        name: "Brick Clay (Ferruginous Illite–Kaolinite)",
        agency: "NIST",
        locality: "Potomac Group Coastal Plain Clay, Maryland / D.C.",
        latitude: 38.9400,
        longitude: -76.9200,
        material_category: "wild_clay",
        citation: "National Institute of Standards & Technology Certificate SRM 679 (Brick Clay)",
        doi_or_url: "https://tsapps.nist.gov/srmext/certificates/679.pdf",
        oxides: {
          "SiO2" => 52.07, "Al2O3" => 20.80, "Fe2O3" => 12.94, "CaO" => 0.23,
          "MgO" => 1.25, "Na2O" => 0.18, "K2O" => 2.93, "TiO2" => 0.96,
          "P2O5" => 0.17, "MnO" => 0.22, "LOI" => 8.25
        }.freeze,
        minor_oxides: { "BaO" => 0.05 }.freeze,
        trace_elements_ppm: { "Ba" => 432.0, "Rb" => 190.0, "Zn" => 150.0, "Cr" => 110.0, "Ce" => 105.0, "Sr" => 73.0, "Li" => 72.0 }.freeze,
        petrological_note: "Classic red-firing terracotta / Cone 10 reduction slip clay (CIA = 85.7, ICV = 0.79 < 1.0 mature clay; 12.94% Fe₂O₃(T) shifts strongly into RO flux in reduction)."
      ).freeze
    ].freeze

    BY_KEY = CATALOG.index_by(&:key).freeze

    module_function

    def all
      CATALOG
    end

    def find(key)
      BY_KEY[key.to_s.strip.downcase]
    end

    def evaluate(crm_or_key)
      crm = crm_or_key.is_a?(CRM) ? crm_or_key : find(crm_or_key)
      return nil unless crm

      qa = Chemistry::AnalyticalQaService.call(raw_oxides: crm.oxides, minor_oxides: crm.minor_oxides)
      minors = crm.minor_oxides
      non_vol_minors = minors.slice(*Chemistry::UmfCalculator::MINOR_FIRED_OXIDES).values.sum(&:to_f)
      target_sum = non_vol_minors >= 0.5 ? (100.0 - non_vol_minors).clamp(10.0, 100.0) : 100.0
      majors = CeramicOxides.normalize(crm.oxides, precision: 4, target_sum: target_sum)

      weathering = Chemistry::WeatheringIndicesService.call(majors, material_category: crm.material_category)
      normative = Chemistry::NormativeMineralogyService.call(majors, material_category: crm.material_category, minor_oxides: minors)
      umf_ox = Chemistry::UmfCalculator.call(majors, minor_oxides: minors, atmosphere: "oxidation")
      umf_red = Chemistry::UmfCalculator.call(majors, minor_oxides: minors, atmosphere: "reduction")
      coe = Chemistry::CoeCalculator.call(umf_ox, oxides: majors, minor_oxides: minors)
      melt_ox = Chemistry::MeltPhysicsService.call(majors, minor_oxides: minors, atmosphere: "oxidation", target_cone: "10")
      melt_red = Chemistry::MeltPhysicsService.call(majors, minor_oxides: minors, atmosphere: "reduction", target_cone: "10")

      assay_stub = Struct.new(:oxides, :minor_oxides, :trace_elements_ppm, :verified_lab?, :analysis_method, keyword_init: true).new(
        oxides: majors,
        minor_oxides: minors,
        trace_elements_ppm: crm.trace_elements_ppm,
        verified_lab?: true,
        analysis_method: "xrf"
      )
      sample_stub = Struct.new(:crushed_rock?, :wood_ash?, :material_category, :geologic_unit, :latitude, :longitude, keyword_init: true).new(
        crushed_rock?: crm.material_category == "crushed_rock",
        wood_ash?: false,
        material_category: crm.material_category,
        geologic_unit: nil,
        latitude: crm.latitude,
        longitude: crm.longitude
      )
      hazards = Chemistry::HazardScreenerService.call(assay_result: assay_stub, user_sample: sample_stub, nearby_minerals: [])

      Evaluation.new(
        crm: crm,
        qa_check: qa,
        normalized_oxides: majors,
        weathering: weathering,
        normative: normative,
        umf_oxidation: umf_ox,
        umf_reduction: umf_red,
        coe_report: coe,
        melt_oxidation: melt_ox,
        melt_reduction: melt_red,
        hazard_report: hazards
      )
    end

    def evaluate_all
      CATALOG.map { |crm| evaluate(crm) }
    end
  end
end
