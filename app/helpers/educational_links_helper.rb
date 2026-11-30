# frozen_string_literal: true

module EducationalLinksHelper
  SERC_CAS_PHASE_DIAGRAM_URL = "https://serc.carleton.edu/research_education/equilibria/ternary_diagrams.html"
  GLAZY_SEARCH_BASE_URL = "https://glazy.org/search"

  # Builds a clean Glazy.org recipe explorer link pre-scoped around a material or
  # blend's fired Seger UMF SiO2 and Al2O3 coordinates so potters can inspect
  # crowd-tested fired glaze photos along the same Si:Al slope on the Stull chart.
  def glazy_similar_umf_url(umf)
    return GLAZY_SEARCH_BASE_URL unless umf.is_a?(Hash)

    sio2 = umf.dig("glass_formers", "SiO2") || umf["SiO2"]
    al2o3 = umf.dig("intermediates", "Al2O3") || umf["Al2O3"]
    return GLAZY_SEARCH_BASE_URL if sio2.blank? || al2o3.blank?

    raw_si = [ sio2.to_f, 0.01 ].max
    raw_al = [ al2o3.to_f, 0.01 ].max
    # Scale proportionally into Glazy's fired glaze domain [Al2O3 <= 1.5, SiO2 <= 12.0]
    # so unfluxed clays/kaolins preserve their true molar Si:Al slope!
    scale = [ 1.0, 1.5 / raw_al, 12.0 / raw_si ].min
    si_f = (raw_si * scale).clamp(0.5, 12.0).round(2)
    al_f = (raw_al * scale).clamp(0.05, 1.5).round(2)

    query = {
      base_type: 460,
      analysisName: "umfAnalysis",
      photo: "true",
      sio2_min: [ (si_f - 0.5).round(2), 0.3 ].max,
      sio2_max: (si_f + 0.5).round(2),
      al2o3_min: [ (al_f - 0.1).round(2), 0.02 ].max,
      al2o3_max: (al_f + 0.1).round(2)
    }
    "#{GLAZY_SEARCH_BASE_URL}?#{URI.encode_www_form(query)}"
  end

  def learn_petrography_resources
    [
      {
        title: "Virtual Microscope (Open University / JISC)",
        badge: "Interactive PPL / XPL Thin Sections",
        url: "https://www.virtualmicroscope.org/",
        description: "Rotate plane-polarized (PPL) and cross-polarized (XPL) petrographic thin sections of UK, European, and global granites, basalts, andesites, limestones, and sandstones — ideal for recognizing albite polysynthetic twinning, perthitic microcline, and quartz undulose extinction."
      },
      {
        title: "OpenGeology: Introduction to Mineralogy & Petrology",
        badge: "CC-BY Open Textbooks",
        url: "https://opengeology.org/Mineralogy/",
        description: "Dexter Perkins' open-access university mineralogy textbook (paired with Dexter's & John Brady's Igneous and Metamorphic Petrology OER) covering phyllosilicate 1:1 vs. 2:1 sheet structures, feldspar solid solution, and Bowen's reaction series."
      },
      {
        title: "Handbook of Mineralogy (Mineralogical Society of America)",
        badge: "Free Reference PDFs",
        url: "https://handbookofmineralogy.org/",
        description: "Single-page crystallographic, optical, specific-gravity, cleavage, and chemical analysis sheets for 5,000+ mineral species — direct ground truth for Step 2 hand-specimen Mohs, SG, and streak observations."
      },
      {
        title: "RRUFF Project & USGS OFR 01-041 Clay XRD Guide",
        badge: "XRD & Raman Identification",
        url: "https://pubs.usgs.gov/of/2001/0041/",
        description: "USGS Open-File Report 01-041 interactive flow diagram for distinguishing kaolinite (7 Å, collapses at 550 °C), illite (10 Å), and expandable smectite (14 → 17 Å ethylene glycol) alongside RRUFF Raman/XRD reference spectra."
      }
    ]
  end

  def learn_glaze_science_resources
    [
      {
        title: "SERC Carleton: Teaching Phase Equilibria & Ternary Melts",
        badge: "Interactive CAS / KASH Diagrams",
        url: SERC_CAS_PHASE_DIAGRAM_URL,
        description: "Interactive CaO–Al2O3–SiO2 (1170 °C anorthite–wollastonite–tridymite eutectic) and K2O–Al2O3–SiO2 lever-rule visualizations explaining why 70:30 wild-clay/rock + whiting/ash blends suddenly melt into clear celadon glass."
      },
      {
        title: "Digitalfire Ceramic Reference Library (Tony Hansen)",
        badge: "Oxides, Mechanisms & Insight XML",
        url: "https://digitalfire.com/",
        description: "Comprehensive studio engineering encyclopedia covering LOI gas-evolution schedules, carbon-core bloating, cristobalite/quartz inversion dunting, thermal expansion, and Desktop Insight / Insight-Live XML workflows."
      },
      {
        title: "Glazy.org Open Recipe & Stull Chart Community",
        badge: "UMF & Fired Test Photos",
        url: "https://glazy.org/",
        description: "Crowd-tested ceramic recipe repository with interactive Stull Al2O3 vs. SiO2 charts, firing-cone filters, and direct Insight XML import compatible with DCI Tailor's `.xml` export bundles."
      },
      {
        title: "The Clay Minerals Society (CMS) Source Clays Repository",
        badge: "Lab Clay Standards",
        url: "https://www.clays.org/sourceclays/",
        description: "Physical benchmark standards (KGa-1b low-defect Georgia kaolinite, SWy-3 Wyoming Na-montmorillonite, IMt-2 Silver Hill illite) used to calibrate studio levigation, CEC methylene-blue/activity, and thermal shrinkage."
      }
    ]
  end

  def learn_international_portals
    [
      {
        region: "Canada & BC MINFILE",
        agencies: "NRCan GEOSCAN · BC MINFILE WFS · Ontario OGS · Québec SIGÉOM",
        url: "https://minfile.gov.bc.ca/",
        highlights: "Live DataBC MINFILE WFS (16,000+ occurrences), Cypress Hills Whitemud clays (SK/AB), Blue Mountain nepheline syenite & Verona pegmatites (ON), Buckingham feldspar (QC), Sumas & Lang Bay clays (BC)."
      },
      {
        region: "UK & Ireland Tellus",
        agencies: "British Geological Survey (BGS 625k OGC API) · GSI & GSNI Tellus XRF",
        url: "https://www.gsi.ie/en-ie/programmes-and-projects/tellus",
        highlights: "High-density Tellus soil/stream XRF CSVs (1 site / 4 km²), Cornwall Stone & kaolin, Bovey/Wareham ball clays, Staffordshire Etruria Marl, Belleek pegmatite, and Lough Neagh ball clays."
      },
      {
        region: "Nordics (SE, FI, NO, DK)",
        agencies: "Sweden SGU OGC API · Finland GTK Hakku · Norway NGU · Denmark GEUS · NODD",
        url: "https://www.sgu.se/en/",
        highlights: "CC-BY 4.0 OGC APIs & Nordic Ore Deposit Database: Höganäs stoneware clays & Ytterby pegmatites (SE), Evje-Iveland feldspars & Egersund anorthosite (NO), Somero clay & Kemiö feldspar (FI), Bornholm kaolin (DK)."
      },
      {
        region: "Netherlands & Flanders (NL, BE)",
        agencies: "PDOK / BRO & TNO DINOloket · Flanders DOV · EuroGeoSurveys EGDI",
        url: "https://www.dinoloket.nl/en",
        highlights: "1:50k BRO Quaternary fluvial clay models: Tegelen & Brunssum stoneware clays, calcareous Gouda/Delft Rhine-Meuse clays (near EKWC), and Belgian Oligocene Boom clay."
      },
      {
        region: "DACH (Germany, Austria & Switzerland)",
        agencies: "BGR Germany · GeoSphere Austria (GBA) · swisstopo · EuroGeoSurveys GEMAS",
        url: "https://geoportal.bgr.de/",
        highlights: "Westerwald salt-glaze stoneware clays, Meißen/Seilitz primary kaolin, Bavarian Oberpfalz Tirschenreuth pegmatites, Eifel trass, Burgenland Stoob clays, and Swiss Molasse marls."
      },
      {
        region: "Australia & CSIRO SLGA",
        agencies: "Geoscience Australia (OZCHEM / NGSA) · CSIRO Soil & Landscape Grid (SLGA)",
        url: "https://www.esoil.io/TERNLandscapes/Public/Pages/SLGA/",
        highlights: "60,000+ OZCHEM XRF analyses plus CSIRO 90 m spectroscopic Kaolinite/Illite/Smectite predictions, Bendigo Goldfields clays, Gulgong & Williamstown kaolins, and Greenbushes LCT pegmatites."
      },
      {
        region: "New Zealand",
        agencies: "GNS Science Petlab & QMAP 1:250k WFS",
        url: "https://pet.gns.cri.nz/",
        highlights: "220,000+ Petlab rock/mineral records, Northland Matauri Bay ultra-pure halloysite, Taupō rhyolitic pumice natural glazes, and Nelson feldspathic clays."
      },
      {
        region: "Japan & South Korea",
        agencies: "GSJ (AIST) Seamless 1:200k English WMS · KIGAM GeoBigData Korea",
        url: "https://data.kigam.re.kr/",
        highlights: "Japan Seto/Mino Kibushi & Gairome, Shigaraki, Mashiko & Arita Izumiyama stone; Korea Hadong-Sancheong halloysite, Icheon/Yeoju Buncheong clays, Gangjin celadon & Mungyeong tea-bowl stone."
      },
      {
        region: "South Africa & Global Priors",
        agencies: "Council for Geoscience (CGS) · Ito & Wagai (2017) Clay Priors · MERIT-Hydro · OSM",
        url: "https://portal.earthchem.org/",
        highlights: "Cape Granite primary kaolins, global Ito & Wagai (2017) + SoilGrids subsoil kaolinite/illite/smectite priors, global MERIT-Hydro upstream watersheds, and multilingual OpenStreetMap quarries."
      }
    ]
  end

  def learn_python_snippet
    <<~PYTHON
      import numpy as np
      import pandas as pd

      # 1. Load a DCI Tailor Geochemistry CSV export (exact ScientificCsvSerializer headers)
      df = pd.read_csv("sample-geochemistry.csv")
      ox_cols = [
          "SiO2_wt_pct", "Al2O3_wt_pct", "Fe2O3_wt_pct", "CaO_wt_pct", "MgO_wt_pct",
          "Na2O_wt_pct", "K2O_wt_pct", "TiO2_wt_pct", "P2O5_wt_pct", "MnO_wt_pct"
      ]

      # 2. Centered Log-Ratio (CLR) transform (Aitchison, 1986) on 10-oxide anhydrous subcomposition
      comp = df[ox_cols].clip(lower=5e-3)
      comp = comp.div(comp.sum(axis=1), axis=0) * 100.0
      log_comp = np.log(comp)
      clr = log_comp.sub(log_comp.mean(axis=1), axis=0)

      # 3. Nesbitt & Young (1982) + McLennan (1993) silicate CaO* molar CIA
      m_al = df["Al2O3_wt_pct"] / 101.96
      m_ca_ap = (df["CaO_wt_pct"] / 56.08 - (10.0 / 3.0) * (df["P2O5_wt_pct"] / 141.94)).clip(lower=0.0)
      m_na = df["Na2O_wt_pct"] / 61.98
      m_k  = df["K2O_wt_pct"] / 94.20
      m_ca_star = np.where(df["LOI_wt_pct"] >= 2.5, np.minimum(m_ca_ap, m_na), m_ca_ap)
      df["CIA_molar"] = (100.0 * m_al / (m_al + m_ca_star + m_na + m_k)).round(1)
      print(df[["title", "SiO2_wt_pct", "Al2O3_wt_pct", "cia", "CIA_molar", "umf_si_al_molar"]])
    PYTHON
  end

  def learn_r_snippet
    <<~RSCRIPT
      library(compositions)

      # 1. Read DCI Tailor tidy geochemistry CSV export
      dci <- read.csv("sample-geochemistry.csv", stringsAsFactors = FALSE)
      ox_cols <- c(
        "SiO2_wt_pct", "Al2O3_wt_pct", "Fe2O3_wt_pct", "CaO_wt_pct", "MgO_wt_pct",
        "Na2O_wt_pct", "K2O_wt_pct", "TiO2_wt_pct", "P2O5_wt_pct", "MnO_wt_pct"
      )

      # 2. Replace rounded zeros (Martin-Fernandez et al., 2003), close to 100%, & compute ILR
      raw_mat <- as.matrix(dci[, ox_cols])
      raw_mat[is.na(raw_mat) | raw_mat <= 0] <- 5e-3
      X <- acomp(raw_mat)
      ilr_coords <- ilr(X)

      # 3. Plot CaO-Al2O3-SiO2 ceramic ternary projection
      cas_mat <- pmax(as.matrix(dci[, c("CaO_wt_pct", "Al2O3_wt_pct", "SiO2_wt_pct")]), 5e-3)
      plot(acomp(cas_mat), pch = 19, col = "#1E4E79", main = "DCI Tailor CAS Ternary Projection")
    RSCRIPT
  end
end
