# frozen_string_literal: true

module Guidance
  # Directory of real-world geoanalytical, ceramic testing, and environmental soil
  # laboratories, plus sample-prep checklists and tailored lab-order specifications.
  class LabDirectory
    LABS = [
      {
        key: "wsu_geoanalytical",
        name: "WSU Peter Hooper GeoAnalytical Lab",
        city: "Pullman",
        region: "Washington",
        country: "USA",
        area_group: "north_america",
        lat: 46.7305,
        lng: -117.1620,
        lab_type: "University Geoanalytical Lab",
        single_sample_friendly: true,
        services: [ "WD-XRF Major Oxides + LOI", "ICP-MS Trace Elements", "Single-Sample Commercial & Academic Submissions" ],
        typical_package: "Whole-rock XRF major oxides + trace elements (27+ elements)",
        notes: "Accepts external single-sample submissions from rockhounds and studios; requires dry, clean, pulverized or chip sample (ask lab for current minimum grams and fee schedule).",
        url: "https://environment.wsu.edu/facilities/geoanalytical-lab/"
      },
      {
        key: "orton_ceramics",
        name: "Orton Materials Testing & Research Center",
        city: "Westerville",
        region: "Ohio",
        country: "USA",
        area_group: "north_america",
        lat: 40.1262,
        lng: -82.9291,
        lab_type: "Ceramic Materials Testing Lab",
        single_sample_friendly: true,
        services: [ "XRF Oxide Analysis", "Loss on Ignition (LOI)", "Thermal Expansion (Dilatometer)", "Particle Size & Firing Tests" ],
        typical_package: "Ceramic raw-material XRF + LOI + physical ceramic characterization",
        notes: "Specializes specifically in clays, feldspars, glazes, and ceramic raw materials rather than mining exploration.",
        url: "https://www.ortonceramic.com/"
      },
      {
        key: "hamilton_analytical_ny",
        name: "Hamilton Analytical Lab (Hamilton College)",
        city: "Clinton",
        region: "New York",
        country: "USA",
        area_group: "north_america",
        lat: 43.0518,
        lng: -75.4063,
        lab_type: "University Geoanalytical Lab",
        single_sample_friendly: true,
        services: [ "WD-XRF Major Oxides + LOI", "Trace Elements (Thermo ARL Perform'X)" ],
        typical_package: "Whole-rock borate-fusion WD-XRF major oxides + LOI",
        notes: "Academic geoanalytical facility in central New York that accepts external academic and commercial whole-rock, sediment, and soil submissions; email HAL@hamilton.edu to confirm current single-sample rates and prep guidelines.",
        url: "https://www.hamilton.edu/academics/analytical-lab"
      },
      {
        key: "ncsu_aif_nc",
        name: "NC State Analytical Instrumentation Facility (AIF)",
        city: "Raleigh",
        region: "North Carolina",
        country: "USA",
        area_group: "north_america",
        lat: 35.7695,
        lng: -78.6764,
        lab_type: "University Materials Lab",
        single_sample_friendly: true,
        services: [ "WD-XRF Elemental Analysis", "XRD Mineralogy", "ICP-MS / Materials Characterization" ],
        typical_package: "Benchtop WD-XRF elemental analysis + optional XRD clay mineralogy",
        notes: "Shared university user facility serving external academic and non-academic users in the Southeast; ask staff about powder/pellet vs. fused-bead prep and current external rates.",
        url: "https://aif.ncsu.edu/"
      },
      {
        key: "uga_cais_ga",
        name: "UGA Center for Applied Isotope Studies (CAIS)",
        city: "Athens",
        region: "Georgia",
        country: "USA",
        area_group: "north_america",
        lat: 33.9038,
        lng: -83.3775,
        lab_type: "University Analytical Lab",
        single_sample_friendly: true,
        services: [ "XRF Elemental Analysis", "ICP-MS / ICP-OES Trace Metals", "Soil & Sediment Analysis" ],
        typical_package: "XRF major elemental analysis + ICP trace-metal digest",
        notes: "Accepts external public, academic, and commercial soil/geological samples with published per-sample submission intake.",
        url: "https://cais.uga.edu/"
      },
      {
        key: "isgs_champaign_il",
        name: "Illinois State Geological Survey Materials Characterization Lab",
        city: "Champaign",
        region: "Illinois",
        country: "USA",
        area_group: "north_america",
        lat: 40.1020,
        lng: -88.2380,
        lab_type: "State Geological Survey Lab",
        single_sample_friendly: true,
        services: [ "WD-XRF Oxide Analysis", "Quantitative XRD Clay Mineralogy", "Particle Size" ],
        typical_package: "Whole-rock/clay XRF + quantitative XRD clay mineralogy",
        notes: "Known among Midwest potters for accessible clay XRD & XRF characterization; contact the survey lab upfront to confirm external queue availability and pricing.",
        url: "https://isgs.illinois.edu/"
      },
      {
        key: "pomona_xrf_ca",
        name: "Pomona College XRF Laboratory",
        city: "Claremont",
        region: "California",
        country: "USA",
        area_group: "north_america",
        lat: 34.0970,
        lng: -117.7126,
        lab_type: "University Geoanalytical Lab",
        single_sample_friendly: true,
        services: [ "Low-Dilution Lithium Borate Fusion XRF", "Major & Trace Elements + LOI" ],
        typical_package: "Fused-bead whole-rock major oxides + trace elements",
        notes: "Southern California geology XRF lab running lithium tetraborate fusion beads; verify current external/collaborative intake policy with the Geology department before shipping.",
        url: "https://www.pomona.edu/academics/departments/geology"
      },
      {
        key: "actlabs_ancaster",
        name: "Activation Laboratories (Actlabs)",
        city: "Ancaster",
        region: "Ontario",
        country: "Canada",
        area_group: "north_america",
        lat: 43.2188,
        lng: -79.9875,
        lab_type: "Commercial Geochemical Lab",
        single_sample_friendly: false,
        services: [ "Lithium Borate Fusion ICP-OES / ICP-MS (4Litho)", "WD-XRF Whole Rock + LOI", "4-Acid / Aqua-Regia ICP-MS Metals" ],
        typical_package: "Code 4Litho / WRA whole-rock major oxides + LOI (add 4-acid/aqua-regia scan for volatile heavy metals)",
        notes: "Full fusion dissolves refractory minerals (zircon, chromite, quartz); check minimum order fees and do not mail raw soil/clay across US–Canada borders without import permits.",
        url: "https://actlabs.com/"
      },
      {
        key: "als_vancouver",
        name: "ALS Geochemistry — North Vancouver",
        city: "North Vancouver",
        region: "British Columbia",
        country: "Canada",
        area_group: "north_america",
        lat: 49.3075,
        lng: -123.0282,
        lab_type: "Commercial Geochemical Lab",
        single_sample_friendly: false,
        services: [ "ME-XRF26 Whole Rock + LOI", "ME-ICP06 + ME-MS81 Fusion", "4-Acid ICP-MS (ME-MS61)" ],
        typical_package: "ME-XRF26 (major oxides + LOI) plus separate acid-digest trace package for As/Pb/Cd",
        notes: "Commercial exploration lab (typically requires an account / minimum batch fee); ship domestic Canadian soil/clay only unless permitted.",
        url: "https://www.alsglobal.com/en/geochemistry"
      },
      {
        key: "als_reno",
        name: "ALS Geochemistry — Reno",
        city: "Reno",
        region: "Nevada",
        country: "USA",
        area_group: "north_america",
        lat: 39.5296,
        lng: -119.7765,
        lab_type: "Commercial Geochemical Lab",
        single_sample_friendly: false,
        services: [ "ME-XRF26 Whole Rock + LOI", "Fusion ICP-MS Trace Elements", "4-Acid ICP-MS (ME-MS61)" ],
        typical_package: "ME-XRF26 Whole Rock Oxide Package + LOI (plus acid-digest trace metals)",
        notes: "US receiving hub for whole-rock silicate and clay assays; verify minimum invoice/prep fees for single-sample studio submissions.",
        url: "https://www.alsglobal.com/en/geochemistry"
      },
      {
        key: "sgs_lakefield",
        name: "SGS Minerals Geochemistry",
        city: "Lakefield",
        region: "Ontario",
        country: "Canada",
        area_group: "north_america",
        lat: 44.4235,
        lng: -78.2704,
        lab_type: "Commercial Geochemical Lab",
        single_sample_friendly: false,
        services: [ "Borate Fusion XRF Whole Rock + LOI", "4-Acid ICP-MS Trace", "XRD Mineralogy" ],
        typical_package: "GO_XRF76V Whole Rock + LOI (plus optional XRD clay mineralogy)",
        notes: "Offers quantitative XRD alongside whole-rock oxide XRF; verify commercial account minimums and domestic soil shipping rules.",
        url: "https://www.sgs.com/en/services/geochemistry"
      },
      {
        key: "bureau_veritas_vancouver",
        name: "Bureau Veritas Minerals",
        city: "Vancouver",
        region: "British Columbia",
        country: "Canada",
        area_group: "north_america",
        lat: 49.2488,
        lng: -123.0014,
        lab_type: "Commercial Geochemical Lab",
        single_sample_friendly: false,
        services: [ "LF200 / XF700 Whole Rock Fusion + LOI", "4-Acid ICP-MS Trace Elements" ],
        typical_package: "XF700 XRF or LF200 Lithium Borate Fusion Whole Rock + LOI",
        notes: "Accredited whole-rock oxide and trace-element testing; check current minimum batch/account requirements.",
        url: "https://www.bvna.com/"
      },
      {
        key: "lucideon_stoke",
        name: "Lucideon",
        city: "Stoke-on-Trent",
        region: "Staffordshire",
        country: "United Kingdom",
        area_group: "europe_uk",
        lat: 53.0032,
        lng: -2.1862,
        lab_type: "Ceramic Materials Testing Lab",
        single_sample_friendly: true,
        services: [ "Ceramic XRF + LOI", "XRD Mineralogy", "Thermal Expansion & Plasticity", "Food-Contact Leach Testing" ],
        typical_package: "XRF chemical oxide analysis + LOI (and optional EN/FDA metal-release leach test)",
        notes: "Historic British ceramic research center in Stoke-on-Trent specializing in clays, glazes, and tableware leach compliance.",
        url: "https://www.lucideon.com/"
      },
      {
        key: "bgs_keyworth",
        name: "British Geological Survey (BGS) Laboratories",
        city: "Keyworth",
        region: "Nottinghamshire",
        country: "United Kingdom",
        area_group: "europe_uk",
        lat: 52.8794,
        lng: -1.0785,
        lab_type: "National Geological Survey Lab",
        single_sample_friendly: true,
        services: [ "WD-XRF Major & Trace Elements", "ICP-MS", "Quantitative XRD Clay Mineralogy" ],
        typical_package: "XRFS fused-bead whole-rock major oxides + LOI",
        notes: "Accepts external commercial and academic analytical inquiries for rocks, soils, and clays.",
        url: "https://www.bgs.ac.uk/geology-projects/geochemistry-and-mineralogy-laboratories/"
      },
      {
        key: "fgk_hoehr_grenzhausen_de",
        name: "FGK — Forschungsinstitut für Glas | Keramik GmbH",
        city: "Höhr-Grenzhausen",
        region: "Rhineland-Palatinate (Westerwald)",
        country: "Germany",
        area_group: "europe_uk",
        lat: 50.4367,
        lng: 7.6717,
        lab_type: "Ceramic Materials Testing Lab",
        single_sample_friendly: true,
        services: [ "Ceramic XRF + LOI", "XRD Mineralogy", "Thermal Expansion / Plasticity", "Food-Contact Leach Testing" ],
        typical_package: "Silicate ceramic raw-material XRF + LOI + mineralogical characterization",
        notes: "Accredited German ceramic institute in the Westerwald clay district supporting clay, feldspar, and glaze raw-material testing.",
        url: "https://www.fgk-keramik.de/"
      },
      {
        key: "cttc_limoges_fr",
        name: "CTTC — Centre de Transfert de Technologies Céramiques",
        city: "Limoges",
        region: "Nouvelle-Aquitaine",
        country: "France",
        area_group: "europe_uk",
        lat: 45.8617,
        lng: 1.2725,
        lab_type: "Ceramic Materials Testing Lab",
        single_sample_friendly: true,
        services: [ "Ceramic Raw Material Characterization", "Chemical / Thermal Analysis", "XRD & Particle Size" ],
        typical_package: "Ceramic powder/clay chemical & thermal characterization",
        notes: "French ceramic technology and characterization center in Limoges; confirm single-sample quote fees before shipping.",
        url: "https://www.cttc.fr/"
      },
      {
        key: "itc_castellon_es",
        name: "ITC — Instituto de Tecnología Cerámica",
        city: "Castellón",
        region: "Valencian Community",
        country: "Spain",
        area_group: "europe_uk",
        lat: 39.9942,
        lng: -0.0688,
        lab_type: "Ceramic Materials Testing Lab",
        single_sample_friendly: true,
        services: [ "XRF & ICP Clay/Glaze Analysis", "LOI & Thermal Expansion", "Leach Compliance" ],
        typical_package: "Ceramic clay/glaze XRF major oxides + LOI + mineralogical screen",
        notes: "Joint ceramic research and testing center (with Universitat Jaume I) offering accredited raw-material and glaze testing.",
        url: "https://www.itc.uji.es/"
      },
      {
        key: "als_loughrea",
        name: "ALS Geochemistry — Loughrea",
        city: "Loughrea",
        region: "Galway",
        country: "Ireland",
        area_group: "europe_uk",
        lat: 53.1972,
        lng: -8.5675,
        lab_type: "Commercial Geochemical Lab",
        single_sample_friendly: false,
        services: [ "ME-XRF26 Whole Rock + LOI", "ME-MS81 & 4-Acid Trace Elements" ],
        typical_package: "ME-XRF26 major oxide fusion + LOI",
        notes: "Primary European geochemical prep and analytical hub serving UK & EU submitters (check minimum batch fees).",
        url: "https://www.alsglobal.com/en/geochemistry"
      },
      {
        key: "als_pitea",
        name: "ALS Scandinavia / Geochemistry",
        city: "Piteå / Luleå",
        region: "Norrbotten",
        country: "Sweden",
        area_group: "europe_uk",
        lat: 65.3167,
        lng: 21.4833,
        lab_type: "Commercial Geochemical Lab",
        single_sample_friendly: false,
        services: [ "Whole Rock Fusion ICP / XRF", "High-Precision Heavy Metal & Trace ICP-SFMS" ],
        typical_package: "Lithogeochemical major oxides + LOI + separate acid-digest heavy metals",
        notes: "Nordic laboratory accepting rock, clay, and environmental solid samples.",
        url: "https://www.alsglobal.se/"
      },
      {
        key: "uow_geoanalytical_nsw",
        name: "University of Wollongong GeoAnalytical Laboratory",
        city: "Wollongong (Sydney Region)",
        region: "New South Wales",
        country: "Australia",
        area_group: "oceania",
        lat: -34.4054,
        lng: 150.8784,
        lab_type: "University Geoanalytical Lab",
        single_sample_friendly: true,
        services: [ "Fused-Glass ED-XRF Major & Trace Elements", "LOI", "Rock & Soil Prep" ],
        typical_package: "Spectro Xepos fused-glass whole-rock major oxides + LOI",
        notes: "Accepts internal, collaborative, and external commercial whole-rock/soil submissions south of Sydney; verify external prep & per-sample fees.",
        url: "https://www.uow.edu.au/"
      },
      {
        key: "unimelb_mcfp_vic",
        name: "University of Melbourne Characterisation Platforms (MCFP)",
        city: "Melbourne",
        region: "Victoria",
        country: "Australia",
        area_group: "oceania",
        lat: -37.7963,
        lng: 144.9612,
        lab_type: "University Materials Lab",
        single_sample_friendly: true,
        services: [ "ED-XRF Elemental Analysis", "Fusion Bead Prep", "XRD Mineralogy" ],
        typical_package: "Fused-bead XRF major oxides + XRD phase ID",
        notes: "Open-access fee-for-service university platform serving external researchers and industry in Victoria.",
        url: "https://research.unimelb.edu.au/infrastructure/materials-characterisation-and-fabrication-platform"
      },
      {
        key: "qut_carf_qld",
        name: "QUT Central Analytical Research Facility (CARF)",
        city: "Brisbane",
        region: "Queensland",
        country: "Australia",
        area_group: "oceania",
        lat: -27.4772,
        lng: 153.0285,
        lab_type: "University Analytical Lab",
        single_sample_friendly: true,
        services: [ "XRF Whole Rock & Clay Analysis", "XRD Mineralogy", "ICP-OES / ICP-MS" ],
        typical_package: "XRF elemental oxides + optional XRD clay mineralogy",
        notes: "Accepts external commercial and academic sample submissions in Queensland; email carf@qut.edu.au for quote and powder specs.",
        url: "https://www.qut.edu.au/research/why-qut/infrastructure/central-analytical-research-facility"
      },
      {
        key: "als_perth",
        name: "ALS Geochemistry — Perth",
        city: "Perth",
        region: "Western Australia",
        country: "Australia",
        area_group: "oceania",
        lat: -31.9333,
        lng: 115.9667,
        lab_type: "Commercial Geochemical Lab",
        single_sample_friendly: false,
        services: [ "ME-XRF26 Whole Rock + LOI", "Fusion & 4-Acid ICP-MS" ],
        typical_package: "ME-XRF26 major oxides + LOI",
        notes: "Australian analytical hub for rocks, kaolin, and industrial minerals (check single-sample minimums).",
        url: "https://www.alsglobal.com/en/geochemistry"
      },
      {
        key: "intertek_perth",
        name: "Intertek Genalysis",
        city: "Perth",
        region: "Western Australia",
        country: "Australia",
        area_group: "oceania",
        lat: -32.0235,
        lng: 115.9482,
        lab_type: "Commercial Geochemical Lab",
        single_sample_friendly: false,
        services: [ "FB1/XRF Whole Rock Fusion + LOI", "4-Acid & Fusion ICP-MS" ],
        typical_package: "Borate fusion XRF major oxides + LOI",
        notes: "Accredited Australian geochemical lab serving WA, eastern states, and APAC.",
        url: "https://www.intertek.com/minerals/"
      },
      {
        key: "gns_lower_hutt",
        name: "GNS Science Analytical Services",
        city: "Lower Hutt",
        region: "Wellington",
        country: "New Zealand",
        area_group: "oceania",
        lat: -41.2355,
        lng: 174.9182,
        lab_type: "National Geological Lab",
        single_sample_friendly: true,
        services: [ "XRF Whole Rock + LOI", "XRD Clay Mineralogy", "ICP-MS" ],
        typical_package: "Whole-rock XRF major oxides + LOI / XRD mineral ID",
        notes: "New Zealand Earth science institute offering commercial analytical services.",
        url: "https://www.gns.cri.nz/"
      },
      {
        key: "aist_chubu_nagoya_jp",
        name: "AIST Chubu Ceramic & Mineral Research Facilities",
        city: "Nagoya (Seto / Mino Region)",
        region: "Aichi",
        country: "Japan",
        area_group: "asia",
        lat: 35.2202,
        lng: 137.0124,
        lab_type: "National Ceramic Research Institute",
        single_sample_friendly: true,
        services: [ "Ceramic Raw Material Characterization", "XRF / XRD Mineral Evaluation", "Firing Behavior" ],
        typical_package: "Technical consultation & clay/mineral evaluation (check local prefectural yogyo / ceramic test centers in Seto/Tajimi)",
        notes: "Located in Japan's historic Seto/Mino pottery belt; individual Japanese potters also commonly work with prefectural Ceramic Research Centers (窯業技術センター).",
        url: "https://www.aist.go.jp/chubu/en/"
      }
    ].map(&:freeze).freeze

    AREA_GROUPS = [
      [ "all", "All Regions" ],
      [ "north_america", "North America" ],
      [ "europe_uk", "UK & Europe" ],
      [ "oceania", "Australia & New Zealand" ],
      [ "asia", "Asia" ]
    ].freeze

    def self.search(lat: nil, lng: nil, query: nil, region: nil, single_sample_only: false)
      results = LABS.dup

      if region.present? && region != "all"
        results = results.select { |lab| lab[:area_group] == region }
      end

      if single_sample_only
        results = results.select { |lab| lab[:single_sample_friendly] }
      end

      if query.present?
        tokens = query.to_s.strip.downcase.split(/\s+/)
        results = results.select do |lab|
          haystack = [
            lab[:name], lab[:city], lab[:region], lab[:country],
            lab[:lab_type], lab[:typical_package], *lab[:services]
          ].join(" ").downcase
          tokens.all? { |t| haystack.include?(t) }
        end
      end

      if lat.present? && lng.present?
        results.map do |lab|
          dist = Locations::Directory.haversine_km(lat, lng, lab[:lat], lab[:lng])
          lab.merge(distance_km: dist)
        end.sort_by { |lab| lab[:distance_km] || Float::INFINITY }
      else
        results.map { |lab| lab.merge(distance_km: nil) }
      end
    end

    def self.what_to_order(material: nil, use: nil)
      mat = MaterialCatalog.normalize_dug_up_material(material)
      use_norm = MaterialCatalog.normalize_dug_up_use(use)
      mat_label = MaterialCatalog.dug_up_material_info(mat)[:short_label]
      use_label = MaterialCatalog.dug_up_use_info(use_norm)[:short_label]

      heavy_metal_note = "Because ~1000 °C borate fusion can volatilize arsenic, lead, cadmium, and mercury (and sulfide-rich samples can damage platinum crucibles), ask for a SEPARATE aqua-regia or 4-acid ICP-MS digestion (or accredited EPA soil metals screen) for As, Pb, Cd, Cr, Cu, Ni, Zn, plus LECO total sulfur (S) or alkali-fusion fluorine (F) if suspected."
      if mat == "wood_ash"
        heavy_metal_note = "#{heavy_metal_note} Submit your ash in the exact washed or unwashed state you plan to use in the studio (high soluble alkalis and unburned charcoal affect fusion prep)."
      end

      package_name = if mat == "wood_ash"
        "Lithium Borate Fusion Major Oxides + LOI (incl. P2O5, CaO, K2O, MgO, MnO) + Separate Acid-Digest Trace Metals"
      else
        "Lithium Borate Fusion WD-XRF (or Fusion ICP-OES) Major Oxides + LOI (950–1000 °C) + Separate Acid-Digest Heavy Metals"
      end

      email_template = <<~TEXT.strip
        Subject: Single-sample whole-rock oxide + LOI + trace metals quote (#{mat_label})

        Hello,

        I am a ceramic artist testing a single locally collected #{mat_label.downcase} sample for potential #{use_label.downcase} use. Could you let me know if you accept individual external samples, your required dry sample mass (g), turnaround time, minimum order fee, and pricing for:

        1. Whole-rock major oxides by lithium borate fusion WD-XRF or fusion ICP-OES (SiO2, Al2O3, Fe2O3(T), CaO, MgO, Na2O, K2O, TiO2, P2O5, MnO) + gravimetric LOI (~950–1000 °C)
        2. Separate aqua-regia or 4-acid ICP-MS trace/heavy-metal screen (As, Pb, Cd, Ba, Cr, Cu, Co, Ni, Zn)

        I can provide a clean, dry, homogenized sample ready for pulverizing.

        Thank you!
      TEXT

      {
        package_name: package_name,
        why_fusion: "Ask specifically for lithium borate fusion XRF or fusion ICP + LOI for your ceramic major oxides — NOT a soil '4-acid' or aqua-regia agronomic test alone, because acid digests leave quartz/silica undissolved and omit SiO2 and LOI.",
        heavy_metal_note: heavy_metal_note,
        xrd_tip: %w[clay soil].include?(mat) ? "Optional add-on for clays: Quantitative XRD identifies clay minerals (kaolinite vs. illite vs. swelling smectite) and free quartz — dry at ≤60 °C if ordering XRD." : nil,
        email_template: email_template
      }
    end

    def self.sample_prep_steps(material: nil)
      mat = MaterialCatalog.normalize_dug_up_material(material)
      [
        "Collect a representative composite (~200–300 g) from the clean target layer rather than a single atypical pebble.",
        if mat == "rock"
          "Wash mud/lichen off intact rock chips and dry completely; do NOT dry-crush quartz rock without dust extraction."
        else
          "Air-dry or oven-dry at ≤60 °C (100 °C dehydrates 10 Å halloysite and gypsum if you also order XRD), remove visible roots/organics, and homogenize."
        end,
        "Double-bag 100–200 g in clean zip bags labeled with sample ID, date, and GPS coordinates (or ask the lab their exact minimum mass before mailing).",
        "Ship within your own country for raw soil/clay (mailing soil across international borders such as US ↔ Canada is restricted by agricultural quarantine rules without permits). University geology labs and local Extension soil labs are often best for single samples, since commercial mining labs frequently enforce $250–$500+ minimums."
      ]
    end
  end
end
