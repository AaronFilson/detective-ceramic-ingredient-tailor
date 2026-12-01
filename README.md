# DCI Tailor — Wild Clay & Stone Ceramic Guide

[![CI](https://github.com/AaronFilson/detective-ceramic-ingredient-tailor/actions/workflows/ci.yml/badge.svg)](https://github.com/AaronFilson/detective-ceramic-ingredient-tailor/actions/workflows/ci.yml)
[![Deploy](https://github.com/AaronFilson/detective-ceramic-ingredient-tailor/actions/workflows/deploy.yml/badge.svg)](https://github.com/AaronFilson/detective-ceramic-ingredient-tailor/actions/workflows/deploy.yml)
[![Live App](https://img.shields.io/badge/Live_App-dci--tailor.glazecalcapp.com-B84A27)](https://dci-tailor.glazecalcapp.com)
[![Ruby 3.3](https://img.shields.io/badge/Ruby-3.3-CC342D?logo=ruby&logoColor=white)](https://www.ruby-lang.org/)
[![Rails 8.1](https://img.shields.io/badge/Rails-8.1-D30001?logo=rubyonrails&logoColor=white)](https://rubyonrails.org/)
[![PostGIS 16](https://img.shields.io/badge/PostgreSQL_16-PostGIS_3.4-4169E1?logo=postgresql&logoColor=white)](https://postgis.net/)
[![License: MIT](https://img.shields.io/badge/License-MIT-2F6F5E)](LICENSE)

**DCI Tailor** is an open-source field evaluation and laboratory-handoff guide for studio potters working with locally collected clays, rocks, sands, and wood ash.

Natural materials vary dramatically in chemical composition even within a single yard or hillside, so DCI Tailor **does not guess chemical formulas from maps or "X could be Y" heuristics**. Instead, it begins from two honest starting points:

1. **Path 1 — "I dug up `[material]` in my garden, is this good for `[use]`?"** (`/dug-up`)
   - Highlights health, environmental, and kiln hazards to avoid first (garden lead/arsenic contamination, respirable silica, fibrous/asbestiform minerals, caustic wood ash, heavy spars, and kiln shelf meltdowns).
   - Provides step-by-step **DIY physical property checks** (jar settling, slaking & wet sieving, coil plasticity, vinegar carbonate fizz, drying shrinkage, Archimedes specific gravity, streak, and bisque catcher-bowl firing).
   - Connects directly to **Find Me a Lab to Get Chemistry** (`/labs`) once a material passes physical checks.

2. **Path 2 — "I want to find `[target]`, what is in my area?"** (`/find`)
   - Lets the user supply GPS, manual latitude/longitude, or pick from a **searchable global city/region list** (with optional OpenStreetMap Nominatim place search) — with no hardcoded regional starting point.
   - Leads with a **Private Property & Access Reality Check** backed by an **embedded Google Maps Satellite preview** and direct Google Maps links so users can see homes, fences, roads, and off-limits land.
   - Displays **factual regional geology & soil context**, **published historical geochemical survey samples** (highlighting their actual min–max spread/variability), and **documented mineral sites / historic quarries**, paired with physical checks and hazards.

3. **Find a Lab** (`/labs`)
   - Searchable, distance-sortable directory of university geoanalytical, commercial XRF/ICP, and ceramic testing laboratories, plus what package to request (borate fusion XRF/ICP + LOI + heavy metals), a copyable inquiry email, and sample preparation steps.

---

## Tech Stack & Quick Start

- **Backend:** Ruby 3.3, Rails 8.1, PostgreSQL 16 + PostGIS 3.4, Solid Cache, Solid Queue
- **Frontend:** Hotwire (Turbo + Stimulus), Tailwind CSS v4, Importmap, embedded Google Maps Satellite (`maps.google.com/maps?t=k&output=embed`)
- **Public Reference Sources:** Macrostrat v2, national geological survey WFS/OGC APIs, USDA SSURGO, ISRIC SoilGrids v2, USGS MRDS, OpenStreetMap Overpass & Nominatim, and curated published reference assays.

```bash
# 1. Start PostGIS 16 and prepare, migrate, and seed reference data
docker compose up -d db
docker compose run --rm web bin/rails db:prepare db:seed

# 2. Launch at http://localhost:3000
docker compose up web
```

### Running Tests, Linting & Security Audits

```bash
docker compose exec -T web bin/rails test
docker compose exec -T -e SYSTEM_TEST_DRIVER=rack_test web bin/rails test test/system/ceramic_guidance_flows_system_test.rb
docker compose exec -T web bin/rubocop
docker compose exec -T web bin/brakeman --no-pager -q
docker compose exec -T web bin/importmap audit
```

## License

Released under the [MIT License](LICENSE).
