# DCI Tailor — Detective Ceramic Ingredient Tailor

[![CI](https://github.com/AaronFilson/detective-ceramic-ingredient-tailor/actions/workflows/ci.yml/badge.svg)](https://github.com/AaronFilson/detective-ceramic-ingredient-tailor/actions/workflows/ci.yml)
[![Deploy](https://github.com/AaronFilson/detective-ceramic-ingredient-tailor/actions/workflows/deploy.yml/badge.svg)](https://github.com/AaronFilson/detective-ceramic-ingredient-tailor/actions/workflows/deploy.yml)
[![Live App](https://img.shields.io/badge/Live_App-dci--tailor.glazecalcapp.com-B84A27)](https://dci-tailor.glazecalcapp.com)
[![CRM Validation](https://img.shields.io/badge/CRM_Validation-10_NIST_%2F_USGS_Standards-1E4E79)](https://dci-tailor.glazecalcapp.com/methodology)
[![Ruby 3.3](https://img.shields.io/badge/Ruby-3.3-CC342D?logo=ruby&logoColor=white)](https://www.ruby-lang.org/)
[![Rails 8.1](https://img.shields.io/badge/Rails-8.1-D30001?logo=rubyonrails&logoColor=white)](https://rubyonrails.org/)
[![PostGIS 16](https://img.shields.io/badge/PostgreSQL_16-PostGIS_3.4-4169E1?logo=postgresql&logoColor=white)](https://postgis.net/)
[![License: MIT](https://img.shields.io/badge/License-MIT-2F6F5E)](LICENSE)

**DCI Tailor** (*Detective Ceramic Ingredient Tailor*) is an open-source geochemical inference, petrology, and glaze formulation workbench for studio potters, field collectors, and ceramic engineers. Drop a pin anywhere in the world—or upload an EXIF-geotagged outcrop photo, handheld pXRF CSV, or certified laboratory XRF/ICP-MS report—to estimate whole-rock oxide chemistry, normative mineralogy, Unity Molecular Formula (UMF), silicate melt viscosity, and firing hazards for wild clays, crushed rocks, and wood ashes, then export tailored material definitions directly to **[Glazecalc](https://glazecalcapp.com)**, **[Glaze Vault](https://github.com/AaronFilson/glaze-vault)**, Digitalfire Insight XML, GeoJSON, CSV, or BibTeX.

---

## Live Workspace Surfaces

| Surface | Route | Purpose |
| :--- | :--- | :--- |
| **Studio Workbench** | `/` | Split-screen Leaflet + geologic map picker, EXIF GPS extraction, live spatial baseline inference, rockhound & kiln diagnostic logging, UMF/COE/petrology panels, levigation simulator, and hazard screening |
| **Spatial Geochemical Atlas** | `/atlas` | Searchable, filterable world map & catalog of curated national-survey reference assays, QXRD soil horizons, and community-verified lab assays with one-click fork into your workbench |
| **Local Glaze & Body Blends** | `/blends` | 2-material 10% line blends and 3-material 5% triaxial simplex grids (plus studio stock modifiers) scored against Orton cone gloss/matte UMF bands on an interactive Stull $\text{Al}_2\text{O}_3\text{–SiO}_2$ map |
| **Geology & Clay Academy** | `/learn` | Field identification guides, geological survey reading primers, and **15 one-click World Ceramic Benchmarks** (Cornwall Stone, Westerwald, Seto Kibushi, Arita Izumiyama, Blue Mountain Nepheline Syenite, Matauri Bay Halloysite, Hadong Kaolin, etc.) |
| **Scientific Methodology & CRMs** | `/methodology` | Published equations, boundary guards, citation index, and **live self-verifying evaluation of 10 NIST & USGS Certified Reference Materials** (`SRM 97b`, `SRM 70a`, `SRM 76a`, `SRM 679`, `GSP-2`, `RGM-2`, `AGV-2`, `BCR-2`, `BHVO-2`, `SGR-1b`) |

---

## Core Scientific & Petrological Capabilities

### 1. 7-Tier CoDA Spatial Geostatistics (`Inference::BaselineEstimatorService`)
- **Stratigraphic & Hydrologic Spatial Hierarchy:**
  - **Tier 0a — Mapped Bedrock Polygon (`ST_Covers`):** Matches assays inside the exact mapped bedrock polygon (`GeologicUnit.best_covering_for` separates unconsolidated Quaternary surficial drift from Holocene crystalline lavas).
  - **Tier 0b — Upstream Fluvial Catchment (`ST_Covers`):** Delineates upstream drainage basins via **USGS NLDI** (US) and global **MERIT-Hydro** (`MeritWatershedClient`), guarded at $\le 25{,}000\text{ km}^2$ so continental trunk headwaters never override distal deltaic clays.
  - **Tiers 1–3 — Radial `ST_DWithin` Search:** Lithology-matched `15 km` $\rightarrow$ `50 km` $\rightarrow$ unfiltered `50 km` inverse-distance squared kernel weighted by analytical source precision (WD-XRF / ICP-MS > QXRD soil > pXRF).
  - **Tiers 4–5 — Global Lithology & Category Priors:** Petrogenetic rock-family fallback (`syenite` vs `nepheline_syenite`, `anorthosite`, `felsic` glass, etc.) and material category defaults.
- **Compositional Data Analysis (Aitchison, 1986):** Evaluates weighted geometric centers in centered log-ratio (CLR) space on the 11-part simplex ($\text{SiO}_2, \text{Al}_2\text{O}_3, \text{Fe}_2\text{O}_3, \text{CaO}, \text{MgO}, \text{Na}_2\text{O}, \text{K}_2\text{O}, \text{TiO}_2, \text{P}_2\text{O}_5, \text{MnO}, \text{LOI}$) with bounded multiplicative zero-replacement ($\delta \le 0.65 \min_{v>0} v$).
- **Spatial Declustering & Effective Sample Size:** Partitions clustered outcrop samples across latitude-corrected $\cos(\phi)$ spatial grid cells ($W_c = \max_{i \in c} w_i^{(0)}$) and scores confidence via cell-level **Kish (1965)** effective sample size $n_{\text{eff}} = (\sum W_c)^2 / \sum W_c^2$.

### 2. Normative Mineralogy, Melt Physics & Phase Chemistry (`app/services/chemistry/`)
- **Dual-Mode Normative Mineralogy (`NormativeMineralogyService`):**
  - **Igneous CIPW Mode:** Sequential **Cross, Iddings, Pirsson & Washington (1902)** silica-saturation solver with **Middlemost (1989)** class-specific $\text{Fe}_2\text{O}_3/\text{FeO}$ bounds on magnetite, divalent $\text{MnO}$ in ferrosilite, split Forsterite + Fayalite olivine end-members, and **Le Maitre (2002)** + **Irvine & Baragar (1971)** TAS classification.
  - **Sedimentary / Weathering & Hydrothermal Modes:** Constrained non-negative least squares (NNLS) across quartz, kaolinite, illite/muscovite, K-feldspar, albite, anorthite, chlorite, hematite, rutile, apatite, and $\text{LOI}$-bounded calcite/dolomite (plus topaz-fluorite-sericite Cornwall Stone leucogranite mode).
- **Silicate Melt Rheology & Topology (`MeltPhysicsService`):**
  - **Giordano, Russell & Dingwell (2008)** non-Arrhenian Vogel–Fulcher–Tammann ($\log_{10} \eta = A + B / (T\text{(K)} - C)$) melt viscosity curves across Orton cones in oxidation and reduction, with sub-liquidus applicability guards ($\text{Al}_2\text{O}_3 > 30\text{ wt\%}$, $\text{MgO} > 30\text{ wt\%}$, high-carbonate/non-silicate fluxes).
  - **Mysen (1983)** topological non-bridging oxygens per tetrahedron ($\text{NBO/T}$, including $\text{AlPO}_4$ berlinite vs $\text{Ca}_3(\text{PO}_4)_2$ orthophosphate topology) and redox-invariant **Shand (1943)** Aluminum Saturation Index ($\text{ASI}$).
- **Weathering, Expansion & Beneficiation:** **Nesbitt & Young (1982)** silicate $\text{CIA}$ and **Cox et al. (1995)** $\text{ICV}$ (`WeatheringIndicesService`), oxidation/reduction UMF (`UmfCalculator`, separating divalent $\text{FeO}$ flux in reduction), **English & Turner (1927)** thermal expansion (`CoeCalculator`), and mass-conserving $<43\ \mu\text{m}$ **Stokes' Law** clay washing simulation (`LevigationSimulatorService`).

### 3. Field Mineralogy, Lab / pXRF Import & Studio Hazard Screening
- **Bayesian-Style Field Modifiers (`ObservationModifierService`):** Refines baseline intervals from 10% $\text{HCl}$ powder fizz (with strict precedence over cold 5% vinegar), Mohs hardness, streak, cleavage habit, specific gravity, magnet response, UV fluorescence, raw/fired color, Orton cone melt state, plasticity, slaking, compounded wet-to-fired linear shrinkage, and boiling-water absorption.
- **Verified Lab & Handheld pXRF Ingestion (`Lab::VerifiedAssayImporter`, `Lab::PxrfCsvImporter`):** Converts elemental wt%/ppm to stoichiometric oxides, evaluates **Washington (1917) / Rollinson (1993)** analytical sum closure prior to normalization, preserves explicit minor oxides ($\text{Li}_2\text{O}, \text{BaO}, \text{SrO}, \text{ZnO}, \text{ZrO}_2, \text{F}, \text{SO}_3$), and supports opt-in promotion to the moderated community reference atlas.
- **Studio Health & Firing Hazard Screener (`HazardScreenerService`):** Screens for toxic heavy metals ($\text{As}, \text{Pb}, \text{Cd}, \text{Ba}, \text{Cr}, \text{Co}, \text{Ni}, \text{Cu}$), kiln off-gassing ($\text{F} \rightarrow \text{HF}$, $\text{S/SO}_3 \rightarrow \text{SO}_2$), LCT pegmatite $\text{K/Rb}$ pathfinders, IAEA head-of-chain $\text{K-U-Th}$ activity index, ED-pXRF spectral interferences ($\text{As K}\alpha \leftrightarrow \text{Pb L}\alpha$, $\text{Fe K}\beta \leftrightarrow \text{Co K}\alpha$), fibrous/asbestiform amphibole habits, and nearby QXRD smectite, free-quartz, calcite lime-popping, and tubular halloysite risks.

---

## Integrated Open Geochemical, Geological & Soil Providers

| Domain | Upstream Providers & Standards |
| :--- | :--- |
| **Bedrock & Surficial Geology** | **Macrostrat v2** (Global / North America), **BGS OGC API 625k** (UK), **EuroGeoSurveys EGDI 1M WFS** (Continental Europe), **GSJ Seamless v2** (Japan), **Geoscience Australia Surface Geology** (AU), **GNS Science WFS** (NZ), **SGU** (Sweden), **GTK 200k** (Finland), **NGU** (Norway), **GEUS** (Denmark), **TNO / PDOK BRO** (Netherlands) |
| **Whole-Rock & Soil Geochemistry** | **USGS NGDB / ScienceBase**, **USGS Data Series 801** (conterminous US soil geochemistry + QXRD mineralogy), **EarthChem Portal v4**, **GEOROC 2.0**, **NAVDAT**, plus curated national-survey reference suites (**NRCan**, **BGS**, **Tellus IE/NI**, **BGR**, **GeoSphere Austria**, **swisstopo**, **DOV Flanders**, **GA OZCHEM**, **GNS Petlab**, **CGS South Africa**, **GSJ AIST**, **KIGAM Korea**, **SGU/GTK/NGU/GEUS/TNO**) |
| **Pedology & Clay Priors** | **USDA NRCS SSURGO** (SDA Tabular + WFS), **ISRIC SoilGrids v2** (Global 250 m), **CSIRO SLGA / TERN** (Australia 90 m), **Ito & Wagai (2017)** global 2 km subsoil clay-mineralogy priors, **Winkler (1954)** particle-size suitability zones |
| **Hydrology & Mineral Inventories** | **USGS NLDI** (US NHDPlus catchments), **MERIT-Hydro** (global upstream basins), **USGS MRDS**, **BC Geological Survey MINFILE**, **EGDI Minerals4EU**, **OpenStreetMap Overpass** historic clay pits/quarries, optional **Mindat API** |

---

## Interoperable Exports & REST API

Every sample and blend can be exported tailored to its destination (via `?download=1` for file attachment or clipboard copy):

- **Glazecalc JSON & Direct Push:** `GET /samples/:id/export/glazecalc`, `POST /samples/:sample_id/glazecalc_push`, `GET /blends/export_glazecalc`
- **Glaze Vault Native Bundle (`glaze-vault-export` v1):** `GET /samples/:id/export/glaze_vault`, `GET /blends/export_glaze_vault` (includes physical shrinkage/absorption `DataSheet` & full spatial/field provenance)
- **Digitalfire Insight XML:** `GET /samples/:id/export/insight_xml`, `GET /blends/export_insight_xml`
- **RFC 7946 GeoJSON FeatureCollection:** `GET /samples/:id/export/geojson` (sample point, mapped geologic polygon, upstream watershed polygon, chemistry, and provenance)
- **Scientific Flat CSV:** `GET /samples/:id/export/csv` (oxides, minors, trace ppm, UMF, CIA/ICV, CIPW/rational mineralogy, and QA metrics)
- **Dynamic BibTeX Citations (`.bib`):** `GET /samples/:id/export/citations` (cites the exact geological survey, pedological layer, reference assays, and petrological literature used for that sample)
- **Printable Studio Dossiers:** `GET /samples/:sample_id/print_sheet` and `GET /blends/print_sheet`
- **JSON REST API (Bearer Token Auth):** `GET /api/v1/materials` & `GET /api/v1/materials/:id` (manage personal tokens in `/account`)

---

## Tech Stack

- **Backend:** Ruby 3.3, Rails 8.1, PostgreSQL 16 + PostGIS 3.4 (`activerecord-postgis-adapter`, `rgeo`, `rgeo-geojson`), Solid Queue, Solid Cache, ActiveStorage (local disk / AWS S3)
- **Frontend:** Hotwire (Turbo Frames + Turbo Streams + Stimulus), Tailwind CSS v4, Importmap, Leaflet 1.9.4 + Macrostrat / national OGC geologic map overlays, server-rendered inline petrology SVGs (TAS, A–CN–K, Winkler ternary, VFT viscosity, Stull UMF)
- **Deployment & IaC:** Kamal 2 (`config/deploy.yml`, GHCR `arm64` images) + AWS CDK TypeScript infrastructure (`infra/`)
- **Quality & Security:** Minitest + WebMock + Capybara/Selenium headless Chrome system tests, RuboCop (`rubocop-rails-omakase`), Brakeman, `importmap audit`

---

## Quick Start (Docker Compose)

```bash
# 1. Start PostGIS 16 and prepare, migrate, and seed the database
#    Seeds 118 reference assays (USGS NGDB + USGS DS-801 QXRD soils + 15-country international suite)
#    and 63 curated ceramic mineral occurrences (PNW + international)
docker compose up -d db
docker compose run --rm web bin/rails db:prepare db:seed

# 2. Launch the Studio Workbench at http://localhost:3000
docker compose up web
```

### Geochemical & Administrative Rake Tasks

```bash
# Seed or refresh curated international ceramic assays & mineral occurrences
docker compose exec -T web bin/rails geochem:seed_international
docker compose exec -T web bin/rails geochem:seed_mineral_occurrences

# Import external USGS, DS-801 QXRD, EarthChem, GEOROC, NAVDAT, or international survey CSV/TSV files
docker compose exec -T web bin/rails "geochem:import_usgs[db/seeds/sample_assays.csv]"
docker compose exec -T web bin/rails "geochem:import_usgs_ds801[db/seeds/sample_ds801_soils.csv]"
docker compose exec -T web bin/rails "geochem:import_earthchem[path/to/earthchem.csv]"
docker compose exec -T web bin/rails "geochem:import_georoc[path/to/georoc.csv]"
docker compose exec -T web bin/rails "geochem:import_navdat[path/to/navdat.csv]"
docker compose exec -T web bin/rails "geochem:import_international_csv[path/to/survey.csv,bgs_uk]"
docker compose exec -T web bin/rails "geochem:import_minfile_csv[path/to/minfile.csv,bc_minfile]"

# Fetch & bulk-import regional USGS ScienceBase NGDB files (WA, OR, PNW, CA, or min_lat,min_lng,max_lat,max_lng)
docker compose exec -T web bin/rails "geochem:fetch_usgs_region[PNW]"

# Grant or revoke atlas moderation admin privileges
docker compose exec -T web bin/rails "users:grant_admin[potter@example.com]"
```

### Running Tests, Linting & Security Audits

```bash
docker compose exec -T web bin/rails test
docker compose exec -T -e SYSTEM_TEST_DRIVER=rack_test web bin/rails test test/system/studio_workbench_system_test.rb
docker compose exec -T web bin/rubocop
docker compose exec -T web bin/brakeman --no-pager -q
docker compose exec -T web bin/importmap audit
```

---

## License

Released under the [MIT License](LICENSE).

## Related pottery projects

Part of an open-source ceramics toolset built alongside [Updraft Pottery Studio](https://updraftpotterystudio.com) by Aaron Filson:

- **Studio & Pots:** [Updraft Pottery Studio](https://updraftpotterystudio.com) ([repo](https://github.com/AaronFilson/updraftwebsite)): live ceramics storefront in Tacoma, WA with static gallery pages and stock-aware Square checkout
- **Glaze & Clay Chemistry:**
  - [Glazecalc](https://glazecalcapp.com) ([repo](https://github.com/AaronFilson/glazecalc)): free web glaze chemistry calculator (UMF, limits, swaps, firing logs, 57 languages, MCP)
  - [`glazecalc-core`](https://github.com/AaronFilson/glazecalc-core): pure, stateless glaze and clay-body chemistry library powering Glazecalc and Glaze Vault
  - [`glazecalc-catalog`](https://github.com/AaronFilson/glazecalc-catalog): verified oxide, Orton/SK cone, limit formula, density, expansion, and material tables
  - [`glaze-vault`](https://github.com/AaronFilson/glaze-vault): encrypted offline desktop and mobile recipe vault built on Glazecalc's chemistry engine
- **Kiln Engineering:**
  - [`kilndesigner`](https://github.com/AaronFilson/kilndesigner): kiln heat loss, burner and element sizing, masonry arch checks, and buildable 3D/PDF/DXF plans
  - [`kilnscrub`](https://github.com/AaronFilson/kilnscrub): exhaust scrubber designer, CAD/BOM build-packet exporter, and controller for wood, gas, soda, and salt kilns
- **Community Studio Ops:** [`studiomanager`](https://github.com/AaronFilson/studiomanager): operations platform for community pottery studios covering pieces, kiln queues, firing fees, ledger, and glaze books
