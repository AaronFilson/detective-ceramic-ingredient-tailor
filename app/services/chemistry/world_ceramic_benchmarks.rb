# frozen_string_literal: true

module Chemistry
  # Authentic, published ceramic raw-material benchmarks from historic pottery and
  # porcelain districts across the UK, Germany (DACH), Japan, New Zealand, Australia,
  # Canada, and South Africa for 1-click educational exploration on `/learn`.
  class WorldCeramicBenchmarks
    Benchmark = Struct.new(
      :key,
      :reference_external_id,
      :name,
      :country,
      :region,
      :survey_agency,
      :material_category,
      :mineral_separate,
      :latitude,
      :longitude,
      :oxides,
      :minor_oxides,
      :ceramic_tradition,
      :geologic_setting,
      :studio_firing_note,
      :citation,
      :survey_url,
      keyword_init: true
    )

    BENCHMARKS = [
      Benchmark.new(
        key: "cornwall_stone_uk",
        reference_external_id: "BGS-UK-CORNWALL-STONE",
        name: "St Austell Cornwall Stone (China Stone)",
        country: "United Kingdom",
        region: "Cornwall, England",
        survey_agency: "British Geological Survey (BGS)",
        material_category: "crushed_rock",
        latitude: 50.3540,
        longitude: -4.8580,
        oxides: {
          "SiO2" => 72.60, "Al2O3" => 15.60, "Fe2O3" => 0.22, "CaO" => 1.42, "MgO" => 0.14,
          "Na2O" => 3.55, "K2O" => 4.25, "TiO2" => 0.08, "P2O5" => 0.38, "MnO" => 0.03, "LOI" => 1.72
        },
        minor_oxides: { "Li2O" => 0.08, "F" => 0.85 },
        ceramic_tradition: "Staffordshire Bone China & English Celadon / Stoneware Flux",
        geologic_setting: "Partly kaolinized Variscan topaz-fluorite-muscovite leucogranite (St Austell Pluton)",
        studio_firing_note: "Natural low-iron Na-K-Ca feldspathic rock (~7.9 : 1 molar SiO₂:Al₂O₃) that melts smoothly at Cone 8–10; vent kilns between 750–950 °C when firing fluorite-bearing purple stone.",
        citation: "Bristow (1993) & BGS Mineral Dossier: Kaolin and China Stone in Southwest England",
        survey_url: "https://www.bgs.ac.uk/mineralsuk/"
      ),
      Benchmark.new(
        key: "westerwald_stoneware_de",
        reference_external_id: "BGR-DE-WESTERWALD-01",
        name: "Westerwald Salt-Glaze Stoneware Clay",
        country: "Germany (DACH)",
        region: "Höhr-Grenzhausen, Rheinland-Pfalz",
        survey_agency: "BGR Germany",
        material_category: "wild_clay",
        latitude: 50.4530,
        longitude: 7.6740,
        oxides: {
          "SiO2" => 61.80, "Al2O3" => 25.40, "Fe2O3" => 1.25, "CaO" => 0.28, "MgO" => 0.52,
          "Na2O" => 0.22, "K2O" => 2.25, "TiO2" => 1.35, "P2O5" => 0.05, "MnO" => 0.01, "LOI" => 6.85
        },
        minor_oxides: {},
        ceramic_tradition: "Kannenbäckerland Cobalt-Blue Salt-Glazed Stoneware",
        geologic_setting: "Eocene–Oligocene lacustrine disordered kaolinite + illite + fine quartz beds",
        studio_firing_note: "High fine-quartz + illite K2O yields tight <1% absorption at Cone 9–11 and ideal silica activity for NaCl/Na2CO3 vapor glazing.",
        citation: "BGR Rohstoffbericht: Keramische Tone im Westerwald",
        survey_url: "https://www.bgr.bund.de/"
      ),
      Benchmark.new(
        key: "meissen_seilitz_kaolin_de",
        reference_external_id: "BGR-DE-SEILITZ-KAOLIN",
        name: "Meißen / Seilitz Primary Porcelain Kaolin",
        country: "Germany (DACH)",
        region: "Saxony (Elbe Valley)",
        survey_agency: "LfULG Saxony / BGR",
        material_category: "wild_clay",
        latitude: 51.1960,
        longitude: 13.4350,
        oxides: {
          "SiO2" => 54.20, "Al2O3" => 32.10, "Fe2O3" => 0.48, "CaO" => 0.22, "MgO" => 0.18,
          "Na2O" => 0.12, "K2O" => 0.85, "TiO2" => 0.14, "P2O5" => 0.03, "MnO" => 0.01, "LOI" => 11.65
        },
        minor_oxides: {},
        ceramic_tradition: "1710 Böttger / Meissen Hard-Paste European Porcelain",
        geologic_setting: "Hydrothermally/deeply weathered Permian Dobritz pitchstone and quartz porphyry",
        studio_firing_note: "Ultra-low TiO2 + Fe2O3 residual kaolin retaining ~20% fine volcanic quartz — fires pure cool white at Cone 12–14.",
        citation: "LfULG Sachsen Rohstoffgeologie: Kaolinlagerstätte Seilitz",
        survey_url: "https://www.geologie.sachsen.de/"
      ),
      Benchmark.new(
        key: "seto_kibushi_jp",
        reference_external_id: "GSJ-JP-SETO-KIBUSHI",
        name: "Seto / Mino Kibushi Plastic Ball Clay",
        country: "Japan",
        region: "Seto & Tajimi (Aichi / Gifu)",
        survey_agency: "Geological Survey of Japan (AIST)",
        material_category: "wild_clay",
        latitude: 35.2450,
        longitude: 137.1050,
        oxides: {
          "SiO2" => 51.80, "Al2O3" => 32.40, "Fe2O3" => 1.18, "CaO" => 0.22, "MgO" => 0.34,
          "Na2O" => 0.16, "K2O" => 0.88, "TiO2" => 0.95, "P2O5" => 0.04, "MnO" => 0.01, "LOI" => 12.00
        },
        minor_oxides: {},
        ceramic_tradition: "Mino Shino, Oribe & Seto Glazed Stoneware",
        geologic_setting: "Pliocene Tokai Lake Basin underclay beneath woody lignite seams (Seto Group)",
        studio_firing_note: "Humic organic colloids give exceptional throwing plasticity despite coarse kaolinite; hold oxidizing bisque soak at 800–900 °C for clean carbon burnout.",
        citation: "GSJ / AIST Ceramic Raw Materials of the Seto-Mino District",
        survey_url: "https://gbank.gsj.jp/seamless/v2/viewer/?lang=en"
      ),
      Benchmark.new(
        key: "arita_izumiyama_jp",
        reference_external_id: "GSJ-JP-ARITA-IZUMIYAMA",
        name: "Arita Izumiyama Porcelain Stone (Toseki)",
        country: "Japan",
        region: "Arita, Saga Prefecture (Kyushu)",
        survey_agency: "Geological Survey of Japan (AIST)",
        material_category: "crushed_rock",
        latitude: 33.1910,
        longitude: 129.9030,
        oxides: {
          "SiO2" => 78.40, "Al2O3" => 14.20, "Fe2O3" => 0.38, "CaO" => 0.18, "MgO" => 0.16,
          "Na2O" => 0.32, "K2O" => 3.15, "TiO2" => 0.06, "P2O5" => 0.02, "MnO" => 0.01, "LOI" => 3.10
        },
        minor_oxides: {},
        ceramic_tradition: "Early Imari / Arita Blue-and-White Sometsuke Porcelain (c. 1616)",
        geologic_setting: "Hydrothermally sericitized and silicified Miocene rhyolite dyke",
        studio_firing_note: "Natural single-rock porcelain body (~58% quartz, ~28% sericite/illite, ~12% kaolinite); stamp-milled + levigated, or blended 70:30 with limestone/botan-bahi ash for classic celadon glaze!",
        citation: "GSJ / AIST Study on Izumiyama & Amakusa Porcelain Stones",
        survey_url: "https://gbank.gsj.jp/seamless/v2/viewer/?lang=en"
      ),
      Benchmark.new(
        key: "matauri_bay_halloysite_nz",
        reference_external_id: "GNS-NZ-MATAURI-HALLOY",
        name: "Matauri Bay Ultra-Pure Halloysite",
        country: "New Zealand",
        region: "Northland",
        survey_agency: "GNS Science (Petlab / QMAP)",
        material_category: "wild_clay",
        latitude: -35.0390,
        longitude: 173.9020,
        oxides: {
          "SiO2" => 49.80, "Al2O3" => 35.60, "Fe2O3" => 0.24, "CaO" => 0.05, "MgO" => 0.04,
          "Na2O" => 0.06, "K2O" => 0.08, "TiO2" => 0.08, "P2O5" => 0.04, "MnO" => 0.01, "LOI" => 13.95
        },
        minor_oxides: {},
        ceramic_tradition: "High-Translucency Studio Porcelain & Glaze Suspender",
        geologic_setting: "Low-temperature hydrothermal alteration of alkali rhyolite domes in Northland",
        studio_firing_note: "Combined Fe2O3 + TiO2 ~0.32% yields world-benchmark porcelain translucency; nanotubular halloysite morphology requires alignment-aware wedging/casting to prevent anisotropic shrinkage.",
        citation: "Harvey (1996) & GNS Science Northland Halloysite Reference",
        survey_url: "https://pet.gns.cri.nz/"
      ),
      Benchmark.new(
        key: "bendigo_stoneware_au",
        reference_external_id: "GA-AU-BENDIGO-CLAY",
        name: "Bendigo / Epsom Goldfields Stoneware Clay",
        country: "Australia",
        region: "Central Victoria",
        survey_agency: "Geoscience Australia (OZCHEM) / GSV",
        material_category: "wild_clay",
        latitude: -36.7120,
        longitude: 144.3150,
        oxides: {
          "SiO2" => 64.50, "Al2O3" => 22.80, "Fe2O3" => 1.35, "CaO" => 0.18, "MgO" => 0.58,
          "Na2O" => 0.28, "K2O" => 2.45, "TiO2" => 1.05, "P2O5" => 0.04, "MnO" => 0.01, "LOI" => 6.75
        },
        minor_oxides: {},
        ceramic_tradition: "Australian Goldfields Wood-Fire & Salt-Glaze Stoneware (since 1858)",
        geologic_setting: "Deep Cenozoic pallid-zone weathering of Ordovician Castlemaine Group slates",
        studio_firing_note: "Balanced kaolinite-illite-quartz ratio throws smoothly off the wheel and matures to warm buff/toasted orange flashing at Cone 9–11.",
        citation: "Geological Survey of Victoria & Geoscience Australia OZCHEM",
        survey_url: "https://portal.ga.gov.au/"
      ),
      Benchmark.new(
        key: "whitemud_medalta_ca",
        reference_external_id: "NRCAN-SK-WHITEMUD-01",
        name: "Cypress Hills Whitemud Stoneware / Ball Clay",
        country: "Canada",
        region: "Eastend / Medicine Hat (SK–AB)",
        survey_agency: "Natural Resources Canada (NRCan) / SGS",
        material_category: "wild_clay",
        latitude: 49.5120,
        longitude: -108.8210,
        oxides: {
          "SiO2" => 63.20, "Al2O3" => 23.80, "Fe2O3" => 1.15, "CaO" => 0.32, "MgO" => 0.48,
          "Na2O" => 0.22, "K2O" => 1.95, "TiO2" => 0.92, "P2O5" => 0.04, "MnO" => 0.01, "LOI" => 7.85
        },
        minor_oxides: {},
        ceramic_tradition: "Medalta / Plains Pottery & Western Canadian Studio Stoneware",
        geologic_setting: "Late Cretaceous (Maastrichtian) kaolinized feldspathic sands and plastic mudstones",
        studio_firing_note: "Naturally self-grogged with fine arkosic quartz; forgiving drying behavior (<6.5% linear dry shrinkage) and wide Cone 6–10 vitrification range.",
        citation: "Worcester (1950) Clay Resources of Saskatchewan / NRCan",
        survey_url: "https://geoscan.nrcan.gc.ca/"
      ),
      Benchmark.new(
        key: "noordhoek_kaolin_za",
        reference_external_id: "CGS-ZA-NOORDHOEK-KAO",
        name: "Noordhoek Cape Granite Primary Kaolin",
        country: "South Africa",
        region: "Cape Peninsula, Western Cape",
        survey_agency: "Council for Geoscience (CGS)",
        material_category: "wild_clay",
        latitude: -34.1080,
        longitude: 18.3780,
        oxides: {
          "SiO2" => 48.90, "Al2O3" => 36.40, "Fe2O3" => 0.62, "CaO" => 0.09, "MgO" => 0.24,
          "Na2O" => 0.14, "K2O" => 1.15, "TiO2" => 0.48, "P2O5" => 0.04, "MnO" => 0.01, "LOI" => 11.90
        },
        minor_oxides: {},
        ceramic_tradition: "South African Studio Porcelain & White Stoneware",
        geologic_setting: "In-situ saprolitic kaolinization of coarse Neoproterozoic S-type Cape Peninsula Granite",
        studio_firing_note: "Washed <40 µm kaolin fraction from Cape Granite saprolite (raw saprolite yields ~45% clean porcelain kaolin + ~55% coarse quartz/feldspar sand upon levigation).",
        citation: "Heckroodt / Council for Geoscience Kaolin Resources of South Africa",
        survey_url: "https://www.geoscience.org.za/"
      ),
      Benchmark.new(
        key: "evje_glamsland_feldspar_no",
        reference_external_id: "NGU-NO-EVJE-KSPAR",
        name: "Evje–Iveland (Landsverk) Potash Feldspar",
        country: "Norway (Nordics)",
        region: "Agder, Southern Norway",
        survey_agency: "Geological Survey of Norway (NGU)",
        material_category: "crushed_rock",
        mineral_separate: true,
        latitude: 58.5410,
        longitude: 7.8120,
        oxides: {
          "SiO2" => 65.30, "Al2O3" => 18.75, "Fe2O3" => 0.12, "CaO" => 0.32, "MgO" => 0.04,
          "Na2O" => 2.65, "K2O" => 12.45, "TiO2" => 0.02, "P2O5" => 0.02, "MnO" => 0.01, "LOI" => 0.30
        },
        minor_oxides: {},
        ceramic_tradition: "Scandinavian High-Fire Porcelain, Shino & Stiff-Melt Celadon Flux",
        geologic_setting: "Sveconorwegian zoned granitic pegmatite with perthitic microcline cleavage blocks",
        studio_firing_note: "High K2O : Na2O ratio (~4.7 : 1) produces high-viscosity non-running Cone 10–12 melts with low crazing compared to soda spars.",
        citation: "NGU Industrial Minerals: Evje-Iveland Pegmatite Field, Landsverk (CC-BY 4.0)",
        survey_url: "https://www.ngu.no/en"
      ),
      Benchmark.new(
        key: "hoganas_stoneware_se",
        reference_external_id: "SGU-SE-HOGANAS-01",
        name: "Höganäs Rhaetian Refractory Stoneware Clay",
        country: "Sweden (Nordics)",
        region: "Northwest Skåne",
        survey_agency: "Geological Survey of Sweden (SGU)",
        material_category: "wild_clay",
        latitude: 56.2010,
        longitude: 12.5610,
        oxides: {
          "SiO2" => 57.80, "Al2O3" => 27.60, "Fe2O3" => 1.85, "CaO" => 0.34, "MgO" => 0.58,
          "Na2O" => 0.24, "K2O" => 1.65, "TiO2" => 1.22, "P2O5" => 0.04, "MnO" => 0.02, "LOI" => 8.65
        },
        minor_oxides: {},
        ceramic_tradition: "Swedish Höganäs Salt-Glazed & Architectural Stoneware",
        geologic_setting: "Upper Triassic–Lower Jurassic Rhaetian kaolinitic underclay (Höganäs Formation)",
        studio_firing_note: "Refractory alumina backbone resists warping in large sculptural and architectural forms up to Cone 11–12.",
        citation: "SGU Öppna Data: Skåne Mesozoiska Eldfasta Leror (CC-BY 4.0)",
        survey_url: "https://www.sgu.se/en/"
      ),
      Benchmark.new(
        key: "tegelen_rhine_clay_nl",
        reference_external_id: "TNO-NL-TEGELEN-CLAY",
        name: "Tegelen / Brunssum Rhine–Meuse Stoneware Clay",
        country: "Netherlands (Benelux)",
        region: "Limburg (Meuse Valley)",
        survey_agency: "TNO / PDOK Basisregistratie Ondergrond (BRO)",
        material_category: "wild_clay",
        latitude: 51.3345,
        longitude: 6.1620,
        oxides: {
          "SiO2" => 64.80, "Al2O3" => 18.20, "Fe2O3" => 5.15, "CaO" => 0.85, "MgO" => 1.35,
          "Na2O" => 0.55, "K2O" => 2.65, "TiO2" => 0.92, "P2O5" => 0.08, "MnO" => 0.05, "LOI" => 5.38
        },
        minor_oxides: {},
        ceramic_tradition: "Dutch Limburg Stoneware, EKWC Sculptural Bodies & Traditional Slipware",
        geologic_setting: "Early Pleistocene Waalre Formation Rhine–Meuse fluvial floodplain clay",
        studio_firing_note: "Low CaCO3 (unlike calcareous coastal Delftware river clays) allows vitrification to warm iron-toasted brown stoneware at Cone 6–9 without sudden lime melting.",
        citation: "TNO Geological Survey of the Netherlands / DINOloket Clay Inventory",
        survey_url: "https://www.dinoloket.nl/en"
      ),
      Benchmark.new(
        key: "hadong_halloysite_kr",
        reference_external_id: "KIGAM-KR-HADONG-HALLOY",
        name: "Hadong–Sancheong Anorthosite Halloysite",
        country: "South Korea",
        region: "Hadong & Sancheong, Gyeongnam",
        survey_agency: "KIGAM GeoBigData Open Platform",
        material_category: "wild_clay",
        latitude: 35.1950,
        longitude: 127.8420,
        oxides: {
          "SiO2" => 46.90, "Al2O3" => 37.80, "Fe2O3" => 0.68, "CaO" => 0.52, "MgO" => 0.18,
          "Na2O" => 0.28, "K2O" => 0.42, "TiO2" => 0.12, "P2O5" => 0.03, "MnO" => 0.01, "LOI" => 13.05
        },
        minor_oxides: {},
        ceramic_tradition: "Joseon Dynasty White Porcelain (Baekja) & Korean Moon Jars (Dalhangari)",
        geologic_setting: "Deep subtropical-temperate saprolitic weathering of Paleoproterozoic calcic plagioclase anorthosite",
        studio_firing_note: "Rare anorthosite-derived primary halloysite (virtually quartz-free); blend 50:50 with Mungyeong or Icheon feldspathic porcelain stone for authentic warm-white Joseon Baekja.",
        citation: "KIGAM Mineralogical & Geochemical Study of Hadong-Sancheong Kaolin",
        survey_url: "https://data.kigam.re.kr/"
      )
    ].freeze

    def self.all
      BENCHMARKS
    end

    def self.find(key)
      k = key.to_s.strip.downcase
      BENCHMARKS.find { |b| b.key == k }
    end
  end
end
