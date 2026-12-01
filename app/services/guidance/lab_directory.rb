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
        services: [ "XRF Oxide Analysis", "Loss on Ignition (LOI)", "Thermal Expansion (Dilatometer)", "Particle Size & Firing Tests" ],
        typical_package: "Ceramic raw-material XRF + LOI + physical ceramic characterization",
        notes: "Specializes specifically in clays, feldspars, glazes, and ceramic raw materials rather than mining exploration.",
        url: "https://www.ortonceramic.com/"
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
        services: [ "WD-XRF Major & Trace Elements", "ICP-MS", "Quantitative XRD Clay Mineralogy" ],
        typical_package: "XRFS fused-bead whole-rock major oxides + LOI",
        notes: "Accepts external commercial and academic analytical inquiries for rocks, soils, and clays.",
        url: "https://www.bgs.ac.uk/geology-projects/geochemistry-and-mineralogy-laboratories/"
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
        services: [ "Whole Rock Fusion ICP / XRF", "High-Precision Heavy Metal & Trace ICP-SFMS" ],
        typical_package: "Lithogeochemical major oxides + LOI + separate acid-digest heavy metals",
        notes: "Nordic laboratory accepting rock, clay, and environmental solid samples.",
        url: "https://www.alsglobal.se/"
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
        services: [ "XRF Whole Rock + LOI", "XRD Clay Mineralogy", "ICP-MS" ],
        typical_package: "Whole-rock XRF major oxides + LOI / XRD mineral ID",
        notes: "New Zealand Earth science institute offering commercial analytical services.",
        url: "https://www.gns.cri.nz/"
      }
    ].map(&:freeze).freeze

    AREA_GROUPS = [
      [ "all", "All Regions" ],
      [ "north_america", "North America" ],
      [ "europe_uk", "UK & Europe" ],
      [ "oceania", "Australia & New Zealand" ]
    ].freeze

    def self.search(lat: nil, lng: nil, query: nil, region: nil)
      results = LABS.dup

      if region.present? && region != "all"
        results = results.select { |lab| lab[:area_group] == region }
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
