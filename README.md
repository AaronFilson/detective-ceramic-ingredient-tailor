# DCI Tailor — Wild Clay & Wild Glaze Field Guide

[![CI](https://github.com/AaronFilson/detective-ceramic-ingredient-tailor/actions/workflows/ci.yml/badge.svg)](https://github.com/AaronFilson/detective-ceramic-ingredient-tailor/actions/workflows/ci.yml)
[![Deploy](https://github.com/AaronFilson/detective-ceramic-ingredient-tailor/actions/workflows/deploy.yml/badge.svg)](https://github.com/AaronFilson/detective-ceramic-ingredient-tailor/actions/workflows/deploy.yml)
[![Live App](https://img.shields.io/badge/Live_App-dci--tailor.glazecalcapp.com-B84A27)](https://dci-tailor.glazecalcapp.com)
[![Ruby 3.3](https://img.shields.io/badge/Ruby-3.3-CC342D?logo=ruby&logoColor=white)](https://www.ruby-lang.org/)
[![Rails 8.1](https://img.shields.io/badge/Rails-8.1-D30001?logo=rubyonrails&logoColor=white)](https://rubyonrails.org/)
[![PostGIS 16](https://img.shields.io/badge/PostgreSQL_16-PostGIS_3.4-4169E1?logo=postgresql&logoColor=white)](https://postgis.net/)
[![License: MIT](https://img.shields.io/badge/License-MIT-2F6F5E)](LICENSE)

**DCI Tailor** is an open-source, zero-auth, offline-capable field evaluation, empirical studio testing, and laboratory-handoff guide for studio potters working with locally collected clays, rocks, sands, and wood ash.

Natural materials vary dramatically in chemical composition even across a single yard, roadcut, or creek bank, so DCI Tailor **never guesses chemical formulas from geological maps or "X could be Y" heuristics** — and **never treats an empty contamination map as proof of clean soil**. Instead, it guides potters through physical hazard screening, empirical studio testing, factual regional geology, and certified analytical laboratories when exact oxide numbers are needed.

---

## Application Surfaces & Routes

| Route | Surface | Purpose |
| :--- | :--- | :--- |
| `/` | **Field Guide Home** | Two-path entry ("I collected `[material]`" vs. "I want to find `[target]`"), Studio Workbench gateway, Safety Map false-negative warning card, and Companion Suite links |
| `/dug-up` | **Path 1 — Evaluate a Collected Material** | Health/kiln hazard screening first, food-safety myth-busting, `localStorage`-saved DIY physical tests with inline calculators, printable pre-flight sheet, and Firing Paths Guide |
| `/find` | **Path 2 — Explore Regional Context** | Google Maps Satellite private-property reality check, US/UK legal collecting rules, mapped geology & potter glossary, soil depth horizons & plasticity, target-filtered survey assays with observed min–max variability, and mineral occurrences |
| `/studio-tools` | **Studio & Wild Glaze Workbench** | Multi-cone SHAB shrinkage & ASTM C373 boiling absorption log, 5/6/11-step Line & 10/15-point Triaxial wild glaze blend generator, wild firing defect troubleshooter, and XRF + LOI → Glazy / GlazeCalc normalizer |
| `/safety-map` | **Safety & Pollution Screening Map** | Locally vendored Leaflet map + `/safety-map/overlay_data` live hazard aggregator (EPA CIMC/FRS, USGS MRDS, England EA Historic Landfills, global OSM Overpass, PEDP EJAM) with per-registry status transparency |
| `/labs` | **Analytical Lab Directory** | Distance-sortable directory of 26 university geoanalytical, ceramic testing, and commercial XRF/ICP labs (North America, UK/Europe, Australia/NZ, Japan) with **Single-Sample Friendly** filtering, package checklist, and copyable inquiry email |
| `/manifest`, `/service-worker` | **Offline PWA** | Web app manifest and `dci-tailor-v3` Service Worker caching core field-guide pages and locally vendored assets for poor cell coverage |
| `/up` | **Health Check** | Rails / Kamal / Thruster HTTP `200` liveness probe |

---

## Core Workflows

1. **Path 1 — "I collected / dug up `[material]` — is this good for `[use]`?"** (`/dug-up`)
   - **Hazards First:** Screens urban/garden lead & arsenic soil contamination, respirable crystalline silica, fibrous/asbestiform minerals (serpentine/tremolite), caustic wood ash (`pH 11–13`), toxic heavy spars & sulfide/fluoride kiln fumes (`Ba`, `Pb`, `SO₂`, `HF`), and sudden Cone 6 kiln-shelf meltdowns — plus food-safety myth-busting (why overnight vinegar/lemon tests cannot substitute for ASTM C738 / certified liner glazes).
   - **DIY Physical Checks:** Browser-saved (`localStorage`) checklist and printable studio worksheet covering jar settling + flocculation check, levigation & wet sieving, coil plasticity, vinegar carbonate fizz (`CaCO₃` lime-popping screen), inline drying shrinkage, Archimedes specific gravity (`SG`), vitrified porcelain streak, thermal-shock + wet ball-milling, washed vs. unwashed wood ash, and inline SHAB / ASTM C373 boiling absorption.
   - **Firing Paths Guide:** Practical paths for potters with **no kiln yet** (pit/barrel firing basics vs. building an insulated test kiln), **community studio members** (Kiln-Tech Approval Kit + deep alumina-washed double catch cookie), and **home kiln owners** (Cone 06 → Cone 6 → Cone 10 step-ladder and clay-to-glaze melt pivot).

2. **Path 2 — "I want to find `[target]`, what is in my area?"** (`/find`)
   - **Location Picker:** Browser GPS, manual latitude/longitude, curated global city/region presets, or live OpenStreetMap Nominatim place search (`/locations/search`) — with no hardcoded default city.
   - **Access & Land-Ownership Reality Check:** Embedded Google Maps Satellite preview (`t=k`) and direct satellite/search links so rooftops, fences, quarries, and private land are obvious immediately, paired with US BLM/USFS mining-claim rules and UK landowner/Crown Estate/PLA foreshore rules.
   - **Factual Geology, Soils & Survey Variability:** Displays the mapped bedrock/surficial unit with plain-language potter hints, regional soil horizon depths/texture/plasticity, target-filtered historical geochemical assays (highlighting real observed oxide min–max spread, minor/trace elements, and one-click Glazy CSV copy), and documented mineral sites with async background refresh (`POST /find/refresh_occurrences`).

3. **Empirical Studio & Wild Glaze Workbench** (`/studio-tools`)
   - **Multi-Cone SHAB Log:** Tracks wet → dry → fired 100 mm bar shrinkage and boiled vs. dry ASTM C373 absorption across cones in `localStorage` with printable bench tables.
   - **Empirical Line & Triaxial Blends:** Generates catch-cookie-safe 5-, 6-, or 11-step Line Blends and 10- or 15-point Triaxial grids (dry batch weights + volumetric syringe parts) for wild clay + wood ash + local rock without requiring oxide chemistry.
   - **Defect Troubleshooter:** Interactive diagnostic cards for lime-popping, bloating/black-coring, S-cracks/short clay, Cone 6 melt slumping, soluble-salt scumming, crazing vs. shivering, crawling, and caustic ash burns.
   - **XRF + LOI Normalizer:** Checks analytical total closure (`98–101.5%`), computes 100% raw and volatile-free ignited wt%, estimates an ignited Seger UMF (`RO/R₂O = 1.0`), and exports CSV or JSON for Glazy and **[GlazeCalc](https://glazecalcapp.com)**.

4. **Safety & Pollution Screening Map** (`/safety-map`)
   - Queries public cleanup, mine, landfill, and industrial registries concurrently around any coordinate (`1–15 km` radius) and reports explicit per-source status (`ok`, `unavailable`, `skipped`) so upstream timeouts or unmapped historical hazards (leaded paint/gasoline, orchard arsenicals, illegal fill) are never mistaken for "clean" ground.

5. **Find a Lab** (`/labs`)
   - Helps potters request the exact geoanalytical package needed for ceramics — **lithium borate fusion whole-rock major-oxide XRF (or ICP-OES) + Loss on Ignition (`LOI` at `1000 °C`)**, plus a **separate acid-digestion ICP-MS heavy-metal screen (`Pb, As, Cd, Ba, Cr, Ni, Co, Cu, Zn`)** when screening unknown wild materials — with pre-addressed inquiry copy and sample-drying/quartering steps.

### Companion Studio Suite
- **[GlazeCalc](https://glazecalcapp.com):** Create a user account for cloud database saving, custom raw-material libraries, and full UMF / Stull glaze formulation across devices.
- **[Kiln Designer](https://kilndesigner.glazecalcapp.com)** *(under development)*: Design a properly insulated brick or fiber test/studio kiln instead of relying on unsafe makeshift fires.

---

## Public Data Sources

| Domain | Public Providers Integrated |
| :--- | :--- |
| **Bedrock & Surficial Geology** | [Macrostrat v2](https://macrostrat.org/) + national OGC API / WFS / WMS fallback (`Clients::InternationalGeologyClient`): BGS (UK 1:625k), SGU (Sweden), GTK (Finland), NGU (Norway), GEUS (Denmark), PDOK BRO (Netherlands 1:50k), DOV (Flanders), EuroGeoSurveys EGDI (continental Europe), GSJ/AIST Seamless 1:200k (Japan), Geoscience Australia, GNS Science QMAP 1:250k (New Zealand), and optional KIGAM (South Korea) |
| **Pedology & Soil Horizons** | USDA NRCS SSURGO (`Clients::UsdaSsurgoClient`, US) and ISRIC SoilGrids v2 (`Clients::IsricSoilgridsClient`, global) |
| **Published Reference Geochemistry** | Seeded USGS NGDB, USGS Data Series 801 C-horizon soil geochemistry & QXRD mineralogy, curated international ceramic survey literature (`db/seeds/*.csv`), plus bulk CSV importers & optional live clients for EarthChem, GEOROC, NAVDAT, FOREGS/GEMAS, GA OZCHEM, GNS Petlab, NRCan, and GSJ |
| **Mineral Sites & Quarries** | USGS MRDS WFS, BC Geological Survey MINFILE WFS, EuroGeoSurveys EGDI / Minerals4EU WFS, OpenStreetMap Overpass quarry tags, and optional Mindat API |
| **Environmental Hazard Screening** | US EPA Cleanups in My Community (Superfund, RCRA, Brownfields, LUST), US EPA FRS WMS, England Environment Agency Historic Landfills WFS/WMS, USGS MRDS toxic-commodity screening, OpenStreetMap Overpass multi-mirror industrial/landfill/mine/wastewater/military tags, and third-party PEDP EJAM/EJScreen indicators |
| **Geocoding & Satellite Imagery** | Curated global location directory (`Locations::Directory`), OpenStreetMap Nominatim (`Clients::NominatimClient`), Esri/OSM map tiles, and Google Maps Satellite embeds |

---

## Tech Stack & Quick Start

- **Backend:** Ruby 3.3, Rails 8.1, PostgreSQL 16 + PostGIS 3.4 (`activerecord-postgis-adapter`, `rgeo`), Solid Cache, Solid Queue, Thruster, Puma
- **Frontend:** Hotwire (Turbo + Stimulus), Tailwind CSS v4, Propshaft, Importmap, offline PWA Service Worker, locally vendored Leaflet 1.9.4 (`public/vendor/leaflet`), browser `localStorage` persistence, `@media print` worksheets

```bash
# 1. Start PostGIS 16 and prepare, migrate, and seed reference data
docker compose up -d db
docker compose run --rm web bin/rails db:prepare db:seed

# 2. Launch at http://localhost:3000 (override host port with WEB_PORT=3005 if needed)
docker compose up web
```

### Geochemical Seed & Ingestion Rake Tasks

`db:seed` loads curated North American and international reference assays, USGS DS-801 XRD soils, and mineral occurrences out of `db/seeds/`. Additional datasets can be fetched or imported idempotently:

```bash
# Fetch & import USGS ScienceBase NGDB assays by preset (PNW, WA, OR, CA) or bbox (min_lat,min_lng,max_lat,max_lng)
docker compose run --rm web bin/rails "geochem:fetch_usgs_region[PNW]"

# Re-seed curated international ceramic reference assays & mineral occurrences
docker compose run --rm web bin/rails geochem:seed_international

# Import regional CSV/TSV exports (USGS NGDB, USGS DS-801 XRD, EarthChem, GEOROC, NAVDAT, international surveys, MINFILE/EGDI)
docker compose run --rm web bin/rails "geochem:import_usgs[path/to/usgs_ngdb.csv]"
docker compose run --rm web bin/rails "geochem:import_usgs_ds801[path/to/ds801.csv]"
docker compose run --rm web bin/rails "geochem:import_earthchem[path/to/earthchem.csv]"
docker compose run --rm web bin/rails "geochem:import_georoc[path/to/georoc.csv]"
docker compose run --rm web bin/rails "geochem:import_navdat[path/to/navdat.csv]"
docker compose run --rm web bin/rails "geochem:import_international_csv[path/to/gemas.csv,foregs_gemas]"
docker compose run --rm web bin/rails "geochem:import_minfile_csv[path/to/minfile.csv,bc_minfile]"
```

### Optional Environment Variables

All core geology, soil, hazard, and geocoding lookups work out of the box with **zero API keys**. Optional environment variables:

| Variable | Default | Purpose |
| :--- | :--- | :--- |
| `GLAZECALC_URL` | `https://glazecalcapp.com` | Base URL for Companion Studio Suite **GlazeCalc** links |
| `KILN_DESIGNER_URL` | `https://kilndesigner.glazecalcapp.com` | Base URL for Companion Studio Suite **Kiln Designer** *(under development)* links |
| `MINDAT_API_TOKEN` | *(unset)* | Enables optional Mindat locality enrichment during mineral occurrence refresh |
| `GEOROC_API_KEY` | *(unset)* | Enables optional live GEOROC 2.0 igneous geochemical queries |
| `KIGAM_API_KEY` | *(unset)* | Enables South Korea KIGAM GeoBigData 1:50k WMS lithology fallback |
| `SITE_LABEL` / `NOINDEX` | *(unset)* | Setting `SITE_LABEL=staging` or `NOINDEX=1` emits `noindex` meta/headers and the staging banner |

### Running Tests, Linting & Security Audits

```bash
docker compose run --rm -e RAILS_ENV=test web bin/rails test
docker compose run --rm -e RAILS_ENV=test -e SYSTEM_TEST_DRIVER=rack_test web bin/rails test test/system/ceramic_guidance_flows_system_test.rb
docker compose run --rm web bin/rubocop
docker compose run --rm web bin/brakeman --no-pager -q
docker compose run --rm web bin/bundler-audit
docker compose run --rm web bin/importmap audit
```

### Production & Staging Deployment

DCI Tailor deploys as an ARM64 container via **Kamal 2** over **AWS SSM Session Manager** (zero open SSH ports) through [`.github/workflows/deploy.yml`](.github/workflows/deploy.yml), followed by automated HTTPS smoke checks ([`script/live-smoke-check.sh`](script/live-smoke-check.sh)). Full AWS CDK, Nginx, SSM Parameter Store, Kamal, and S3 backup/restore runbooks live in [`deploy/README.md`](deploy/README.md).

---

## Related Pottery Projects

Part of an open-source ceramics toolset built alongside [Updraft Pottery Studio](https://updraftpotterystudio.com) by Aaron Filson:

- **Studio & Pots:** [Updraft Pottery Studio](https://updraftpotterystudio.com) ([repo](https://github.com/AaronFilson/updraftwebsite)): live ceramics storefront in Tacoma, WA with static gallery pages and stock-aware Square checkout
- **Glaze & Clay Chemistry:**
  - [GlazeCalc](https://glazecalcapp.com) ([repo](https://github.com/AaronFilson/glazecalc)): free web glaze chemistry calculator (UMF, limits, swaps, firing logs, 105 languages, MCP)
  - [`glazecalc-core`](https://github.com/AaronFilson/glazecalc-core): pure, stateless glaze and clay-body chemistry library powering GlazeCalc and Glaze Vault
  - [`glazecalc-catalog`](https://github.com/AaronFilson/glazecalc-catalog): verified oxide, Orton/SK cone, limit formula, density, expansion, and material tables
  - [`glaze-vault`](https://github.com/AaronFilson/glaze-vault): encrypted offline desktop and mobile recipe vault built on GlazeCalc's chemistry engine
- **Kiln Engineering:**
  - [Kiln Designer](https://kilndesigner.glazecalcapp.com) ([repo](https://github.com/AaronFilson/kilndesigner)) *(under development)*: first-principles masonry statics, transient heat & combustion, 2D SVG blueprints, BOMs, and printable build plans
  - [`kilnscrub`](https://github.com/AaronFilson/kilnscrub): exhaust scrubber designer, CAD/BOM build-packet exporter, and controller for wood, gas, soda, and salt kilns
- **Community Studio Ops:** [`studiomanager`](https://github.com/AaronFilson/studiomanager): operations platform for community pottery studios covering pieces, kiln queues, firing fees, ledger, and glaze books

## License

Released under the [MIT License](LICENSE).
