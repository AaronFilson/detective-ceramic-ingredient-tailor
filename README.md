# DCI Tailor — Wild Clay & Wild Glaze Field Guide

[![CI](https://github.com/AaronFilson/detective-ceramic-ingredient-tailor/actions/workflows/ci.yml/badge.svg)](https://github.com/AaronFilson/detective-ceramic-ingredient-tailor/actions/workflows/ci.yml)
[![Deploy](https://github.com/AaronFilson/detective-ceramic-ingredient-tailor/actions/workflows/deploy.yml/badge.svg)](https://github.com/AaronFilson/detective-ceramic-ingredient-tailor/actions/workflows/deploy.yml)
[![Live App](https://img.shields.io/badge/Live_App-dci--tailor.glazecalcapp.com-B84A27)](https://dci-tailor.glazecalcapp.com)
[![Ruby 3.3](https://img.shields.io/badge/Ruby-3.3-CC342D?logo=ruby&logoColor=white)](https://www.ruby-lang.org/)
[![Rails 8.1](https://img.shields.io/badge/Rails-8.1-D30001?logo=rubyonrails&logoColor=white)](https://rubyonrails.org/)
[![PostGIS 16](https://img.shields.io/badge/PostgreSQL_16-PostGIS_3.4-4169E1?logo=postgresql&logoColor=white)](https://postgis.net/)
[![License: MIT](https://img.shields.io/badge/License-MIT-2F6F5E)](LICENSE)

**DCI Tailor** is a zero-auth, offline-capable field evaluation, empirical testing, and lab-handoff guide for studio potters working with locally collected clays, rocks, sands, and wood ash.

Natural materials vary dramatically in chemical composition even within a single yard or hillside, so DCI Tailor **does not guess chemical formulas from maps or "X could be Y" heuristics**. Instead, it guides you from honest screening into empirical studio testing or laboratory verification:

1. **Path 1 — "I collected / dug up `[material]` — is this good for `[use]`?"** (`/dug-up`)
   - Highlights critical health, environmental, and kiln hazards first (garden lead/arsenic contamination, respirable silica, fibrous/asbestiform minerals, caustic wood ash, heavy spars, and kiln shelf meltdowns), plus food-safety myth-busting (lemon-test limits vs. ASTM C738 & interior liner-glaze strategy).
   - Provides step-by-step **DIY physical property checks** persisted in browser `localStorage` with printable field sheets (jar settling + flocculation check, levigation & wet sieving, coil plasticity, vinegar carbonate fizz, inline drying shrinkage, Archimedes specific gravity, vitrified porcelain streak, thermal-shock + wet ball-milling, washed vs. unwashed wood ash, and inline SHAB / ASTM C373 boiling absorption).
   - Includes a **Firing Paths Guide** covering no-kiln/pit-fire basics, a Community Studio Kiln-Tech Approval Kit, and Cone 06→6→10 ladders.

2. **Path 2 — "I want to find `[target]`, what is in my area?"** (`/find`)
   - Lets the user supply GPS, manual latitude/longitude, or pick from a **searchable global city/region list** (with optional OpenStreetMap Nominatim place search).
   - Leads with a **Private Property & Access Reality Check** backed by an **embedded Google Maps Satellite preview** and direct Google Maps links, plus US BLM/USFS mining-claim and UK riparian/PLA Thames guidance.
   - Displays **factual regional geology & potter glossary hints**, **soil depth horizons, plasticity index & mineralogy**, **target-filtered historical geochemical samples** (with observed min–max spread, minor/trace elements, and CSV copy), and **documented mineral sites / historic quarries** with async background refresh.

3. **Studio & Wild Glaze Tools** (`/studio-tools`)
   - **Multi-Cone SHAB Shrinkage & Boiling Absorption Log** (persisted in `localStorage` + printable worksheet).
   - **Empirical Line Blend (5/6/11-step) & Triaxial Blend (10/15-point) Generator** for wild clay + wood ash + local rock without requiring UMF chemistry.
   - **Wild Clay & Wild Glaze Defect Troubleshooter** (lime-popping, bloating, cracking, short clay, Cone 6 melt pivots, scumming, crazing vs. shivering, caustic ash).
   - **XRF + LOI Normalizer & Glazy / GlazeCalc Export Helper** (closure check, 100% raw & ignited wt%, approximate Seger UMF, CSV/JSON copy).

4. **Safety & Pollution Screening Map** (`/safety-map`)
   - Interactive locally-vendored Leaflet map querying live US EPA CIMC, EPA FRS tiles, USGS MRDS, England Environment Agency Historic Landfills, global OpenStreetMap Overpass industrial/landfill tags, Macrostrat tiles, and third-party PEDP EJAM/EJScreen indicators — framed around strict false-negative honesty ("0 mapped pins never means clean soil").

5. **Find a Lab** (`/labs`)
   - Searchable, distance-sortable directory of **26 university geoanalytical, ceramic testing, and geochemical laboratories** across North America, UK & Europe, Australia & New Zealand, and Japan — filterable by **Single-Sample Friendly** — plus what package to request (borate fusion XRF/ICP + LOI + separate acid-digest heavy metals), a copyable inquiry email, and sample prep steps.

### Companion Studio Suite
- **[GlazeCalc](https://glazecalcapp.com):** Create a user account for cloud database saving, custom raw-material libraries, and full UMF / Stull glaze formulation.
- **[Kiln Designer](https://kilndesigner.glazecalcapp.com)** *(under development)*: Design a proper brick or fiber test/studio kiln instead of relying on unsafe makeshift fires.

---

## Tech Stack & Quick Start

- **Backend:** Ruby 3.3, Rails 8.1, PostgreSQL 16 + PostGIS 3.4, Solid Cache, Solid Queue
- **Frontend:** Hotwire (Turbo + Stimulus), Tailwind CSS v4, Importmap, offline PWA Service Worker, locally vendored Leaflet 1.9.4, Google Maps Satellite previews
- **Public Reference Sources:** Macrostrat v2, national geological survey WFS/OGC APIs, USDA SSURGO, ISRIC SoilGrids v2, USGS MRDS, EPA CIMC/FRS, PEDP EJAM, UK EA Historic Landfills, OpenStreetMap Overpass & Nominatim, and curated published reference assays.

```bash
# 1. Start PostGIS 16 and prepare, migrate, and seed reference data
docker compose up -d db
docker compose run --rm web bin/rails db:prepare db:seed

# 2. Launch at http://localhost:3000
docker compose up web
```

### Running Tests, Linting & Security Audits

```bash
docker compose run --rm -e RAILS_ENV=test web bin/rails test
docker compose run --rm -e RAILS_ENV=test -e SYSTEM_TEST_DRIVER=rack_test web bin/rails test test/system/ceramic_guidance_flows_system_test.rb
docker compose run --rm web bin/rubocop
docker compose run --rm web bin/brakeman --no-pager -q
docker compose run --rm web bin/importmap audit
```

## License

Released under the [MIT License](LICENSE).
