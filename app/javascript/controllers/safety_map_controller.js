import { Controller } from "@hotwired/stimulus"

// Internal Leaflet map for screening public pollution, cleanup, industrial, and
// third-party PEDP Environmental Justice overlays around any chosen coordinate.
export default class extends Controller {
  static targets = [
    "canvas",
    "coordsLabel",
    "externalGoogleLink",
    "basemapSatBtn",
    "basemapOsmBtn",
    "sitesToggle",
    "epaWmsToggle",
    "ukWmsToggle",
    "macrostratToggle",
    "mineralsToggle",
    "overlayOpacity",
    "opacityReadout",
    "sourceStatus",
    "sitesList",
    "sitesCountBadge",
    "ejPanel",
    "alertsPanel",
    "loadingBadge"
  ]

  static values = {
    lat: Number,
    lng: Number,
    radiusKm: { type: Number, default: 5 },
    overlayUrl: String,
    material: { type: String, default: "clay" },
    use: { type: String, default: "pottery" },
    isUs: { type: Boolean, default: false },
    isUk: { type: Boolean, default: false },
    isEngland: { type: Boolean, default: false },
    isEurope: { type: Boolean, default: false }
  }

  connect() {
    if (!this.hasCanvasTarget || typeof window.L === "undefined") return
    if (!Number.isFinite(this.latValue) || !Number.isFinite(this.lngValue)) return

    this.markerById = new Map()
    this.initMap()
    this.loadOverlayData(this.latValue, this.lngValue)
  }

  disconnect() {
    if (this.abortController) {
      this.abortController.abort()
      this.abortController = null
    }
    if (this.map) {
      this.map.remove()
      this.map = null
    }
  }

  initMap() {
    const L = window.L
    const initialZoom = this.radiusKmValue <= 3 ? 13 : (this.radiusKmValue <= 6 ? 12 : 11)

    this.map = L.map(this.canvasTarget, {
      center: [this.latValue, this.lngValue],
      zoom: initialZoom,
      scrollWheelZoom: true
    })

    this.satelliteLayer = L.tileLayer(
      "https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}",
      {
        maxZoom: 19,
        attribution: "Imagery &copy; Esri, Maxar, Earthstar Geographics, USDA, USGS"
      }
    )

    this.osmLayer = L.tileLayer("https://{s}.tile.openstreetmap.org/{z}/{x}/{y}.png", {
      maxZoom: 19,
      attribution: "&copy; OpenStreetMap contributors"
    })

    this.activeBasemap = "satellite"
    this.satelliteLayer.addTo(this.map)

    const initialOpacity = this.currentOpacity()

    // Verified live US EPA FRS ArcGIS REST /export endpoint:
    // Layers: 0=ACRES (Brownfields), 13=RADINFO, 20=RCRA_TSD, 21=SEMS, 22=SEMS_NPL, 23=TRI
    this.epaWmsLayer = this.createArcgisExportLayer(
      "https://geodata.epa.gov/arcgis/rest/services/OEI/FRS_INTERESTS/MapServer/export",
      {
        layers: "show:0,13,20,21,22,23",
        opacity: initialOpacity,
        attribution: "US EPA Facility Registry Service (Superfund, TRI, RCRA, Brownfields)"
      }
    )

    // Verified live UK Environment Agency Historic Landfills WMS
    this.ukWmsLayer = L.tileLayer.wms(
      "https://environment.data.gov.uk/spatialdata/historic-landfill/wms",
      {
        layers: "Historic_Landfill_Sites",
        format: "image/png",
        transparent: true,
        opacity: initialOpacity,
        attribution: "UK Environment Agency Historic Landfills (OGL)"
      }
    )

    this.macrostratLayer = L.tileLayer("https://tiles.macrostrat.org/carto/{z}/{x}/{y}.png", {
      maxZoom: 16,
      opacity: initialOpacity,
      attribution: "Geologic Map &copy; Macrostrat"
    })

    this.sitesLayerGroup = L.layerGroup()
    this.mineralsLayerGroup = L.layerGroup()

    this.radiusCircle = L.circle([this.latValue, this.lngValue], {
      radius: this.radiusKmValue * 1000,
      color: "#B91C1C",
      weight: 1.5,
      dashArray: "5 5",
      fillColor: "#DC2626",
      fillOpacity: 0.06
    }).addTo(this.map)

    const pinIcon = L.divIcon({
      className: "safety-map-pin",
      html: '<div class="safety-map-pin__dot"></div>',
      iconSize: [22, 22],
      iconAnchor: [11, 11]
    })

    this.marker = L.marker([this.latValue, this.lngValue], {
      icon: pinIcon,
      draggable: true,
      zIndexOffset: 600
    }).addTo(this.map)

    this.marker.on("dragend", (event) => {
      const pos = event.target.getLatLng()
      this.selectPoint(pos.lat, pos.lng)
    })

    this.map.on("click", (event) => {
      this.selectPoint(event.latlng.lat, event.latlng.lng)
    })

    this.syncOverlayVisibility()

    requestAnimationFrame(() => {
      if (this.map) this.map.invalidateSize()
    })
  }

  switchBasemap(event) {
    const mode = event.params.mode
    if (!this.map || !mode || mode === this.activeBasemap) return

    if (mode === "osm") {
      this.map.removeLayer(this.satelliteLayer)
      this.osmLayer.addTo(this.map)
    } else {
      this.map.removeLayer(this.osmLayer)
      this.satelliteLayer.addTo(this.map)
    }
    this.activeBasemap = mode
    this.updateBasemapButtons()
  }

  updateBasemapButtons() {
    const activeCls = "bg-stone-900 text-white border-stone-900"
    const inactiveCls = "bg-white text-stone-700 border-[#D6C7B2] hover:bg-stone-100"

    if (this.hasBasemapSatBtnTarget) {
      this.basemapSatBtnTarget.className = `px-2.5 py-1 rounded-lg border text-xs font-semibold cursor-pointer ${this.activeBasemap === "satellite" ? activeCls : inactiveCls}`
    }
    if (this.hasBasemapOsmBtnTarget) {
      this.basemapOsmBtnTarget.className = `px-2.5 py-1 rounded-lg border text-xs font-semibold cursor-pointer ${this.activeBasemap === "osm" ? activeCls : inactiveCls}`
    }
  }

  toggleOverlay() {
    this.syncOverlayVisibility()
  }

  createArcgisExportLayer(exportUrl, options = {}) {
    const L = window.L
    const ArcgisExportTileLayer = L.TileLayer.extend({
      getTileUrl(coords) {
        const halfWorld = 20037508.342789244
        const tilesPerSide = Math.pow(2, coords.z)
        const tileSpan = (2 * halfWorld) / tilesPerSide
        const minX = -halfWorld + coords.x * tileSpan
        const maxX = minX + tileSpan
        const maxY = halfWorld - coords.y * tileSpan
        const minY = maxY - tileSpan
        const params = new URLSearchParams({
          bbox: `${minX.toFixed(2)},${minY.toFixed(2)},${maxX.toFixed(2)},${maxY.toFixed(2)}`,
          bboxSR: "3857",
          imageSR: "3857",
          size: "256,256",
          format: "png32",
          transparent: "true",
          layers: options.layers || "show:0",
          f: "image"
        })
        return `${exportUrl}?${params.toString()}`
      }
    })

    return new ArcgisExportTileLayer("", {
      opacity: options.opacity ?? 0.7,
      attribution: options.attribution || "",
      maxZoom: 18
    })
  }

  syncOverlayVisibility() {
    if (!this.map) return

    this.toggleLayer(this.sitesLayerGroup, !this.hasSitesToggleTarget || this.sitesToggleTarget.checked)
    this.toggleLayer(this.epaWmsLayer, this.hasEpaWmsToggleTarget && this.epaWmsToggleTarget.checked)
    this.toggleLayer(this.ukWmsLayer, this.hasUkWmsToggleTarget && this.ukWmsToggleTarget.checked)
    this.toggleLayer(this.macrostratLayer, this.hasMacrostratToggleTarget && this.macrostratToggleTarget.checked)
    this.toggleLayer(this.mineralsLayerGroup, this.hasMineralsToggleTarget && this.mineralsToggleTarget.checked)
  }

  toggleLayer(layer, shouldShow) {
    if (!layer || !this.map) return

    if (shouldShow && !this.map.hasLayer(layer)) {
      layer.addTo(this.map)
    } else if (!shouldShow && this.map.hasLayer(layer)) {
      this.map.removeLayer(layer)
    }
  }

  updateOpacity() {
    const val = this.currentOpacity()
    if (this.hasOpacityReadoutTarget) {
      this.opacityReadoutTarget.textContent = `${Math.round(val * 100)}%`
    }
    [this.epaWmsLayer, this.ukWmsLayer, this.macrostratLayer].forEach((layer) => {
      if (layer && typeof layer.setOpacity === "function") {
        layer.setOpacity(val)
      }
    })
  }

  currentOpacity() {
    if (!this.hasOverlayOpacityTarget) return 0.7
    const parsed = parseFloat(this.overlayOpacityTarget.value)
    return Number.isFinite(parsed) ? Math.max(0.15, Math.min(1.0, parsed)) : 0.7
  }

  selectPoint(lat, lng) {
    const cleanLat = Math.max(-90, Math.min(90, Number(lat)))
    const cleanLng = Math.max(-180, Math.min(180, Number(lng)))
    if (!Number.isFinite(cleanLat) || !Number.isFinite(cleanLng)) return

    this.latValue = Number(cleanLat.toFixed(5))
    this.lngValue = Number(cleanLng.toFixed(5))

    if (this.marker) this.marker.setLatLng([this.latValue, this.lngValue])
    if (this.radiusCircle) this.radiusCircle.setLatLng([this.latValue, this.lngValue])

    if (this.hasCoordsLabelTarget) {
      this.coordsLabelTarget.textContent = `${this.latValue.toFixed(4)}, ${this.lngValue.toFixed(4)}`
    }
    if (this.hasExternalGoogleLinkTarget) {
      this.externalGoogleLinkTarget.href = `https://www.google.com/maps?q=${this.latValue.toFixed(5)},${this.lngValue.toFixed(5)}&t=k&z=16`
    }

    try {
      const nextUrl = new URL(window.location.href)
      nextUrl.searchParams.set("lat", this.latValue.toFixed(5))
      nextUrl.searchParams.set("lng", this.lngValue.toFixed(5))
      nextUrl.searchParams.delete("location_key")
      nextUrl.searchParams.set("location_label", `${this.latValue.toFixed(4)}, ${this.lngValue.toFixed(4)}`)
      window.history.replaceState({}, "", nextUrl.toString())
    } catch (_) {
      // ignore history errors
    }

    this.loadOverlayData(this.latValue, this.lngValue)
  }

  async loadOverlayData(lat, lng) {
    if (!this.overlayUrlValue) return

    if (this.abortController) {
      this.abortController.abort()
    }
    this.abortController = new AbortController()

    if (this.hasLoadingBadgeTarget) {
      this.loadingBadgeTarget.classList.remove("hidden")
    }

    try {
      const url = new URL(this.overlayUrlValue, window.location.origin)
      url.searchParams.set("lat", lat.toFixed(5))
      url.searchParams.set("lng", lng.toFixed(5))
      url.searchParams.set("radius_km", String(this.radiusKmValue))
      if (this.materialValue) url.searchParams.set("material", this.materialValue)
      if (this.useValue) url.searchParams.set("use", this.useValue)

      const response = await fetch(url.toString(), {
        headers: { Accept: "application/json" },
        signal: this.abortController.signal
      })

      if (!response.ok) throw new Error(`HTTP ${response.status}`)

      const data = await response.json()
      if (data.region_flags && this.hasUkWmsToggleTarget) {
        this.isEnglandValue = Boolean(data.region_flags.england)
        this.ukWmsToggleTarget.checked = this.isEnglandValue
        this.syncOverlayVisibility()
      }
      this.renderSourceStatuses(data.sources_checked || [])
      this.renderSites(data.sites || [])
      this.renderMineralOccurrences(data.mineral_occurrences || [])
      this.renderEjPanel(data.ej)
      this.renderAlerts(data.alerts || [])
    } catch (error) {
      if (error.name === "AbortError") return
      if (this.hasSourceStatusTarget) {
        this.sourceStatusTarget.innerHTML =
          '<span class="px-2 py-1 rounded-md bg-red-100 text-red-900 border border-red-300 text-[11px] font-semibold">Live overlay request failed — public registries could not be verified right now.</span>'
      }
    } finally {
      if (this.hasLoadingBadgeTarget) {
        this.loadingBadgeTarget.classList.add("hidden")
      }
    }
  }

  renderSourceStatuses(statuses) {
    if (!this.hasSourceStatusTarget) return

    if (!statuses.length) {
      this.sourceStatusTarget.innerHTML = ""
      return
    }

    this.sourceStatusTarget.innerHTML = statuses
      .map((src) => {
        const note = src.message ? ` title="${this.escapeHtml(src.message)}"` : ""
        if (src.status === "error") {
          return `<span${note} class="inline-flex items-center gap-1 px-2 py-0.5 rounded-md bg-red-100 text-red-900 border border-red-300 text-[11px] font-semibold">${this.escapeHtml(src.label)}: Unavailable / Timed Out</span>`
        }
        if (src.status === "unsupported") {
          return `<span${note} class="inline-flex items-center gap-1 px-2 py-0.5 rounded-md bg-stone-100 text-stone-600 border border-stone-300 text-[11px]">${this.escapeHtml(src.label)}: Not covered here</span>`
        }
        if (src.status === "ok") {
          const capNote = src.effective_radius_km && src.effective_radius_km < this.radiusKmValue ? ` (${src.effective_radius_km} km cap)` : ""
          return `<span${note} class="inline-flex items-center gap-1 px-2 py-0.5 rounded-md bg-amber-100 text-amber-950 border border-amber-300 text-[11px] font-semibold">${this.escapeHtml(src.label)}: ${src.count} site(s)${capNote}</span>`
        }
        const capNote = src.effective_radius_km && src.effective_radius_km < this.radiusKmValue ? ` (${src.effective_radius_km} km cap)` : ""
        return `<span${note} class="inline-flex items-center gap-1 px-2 py-0.5 rounded-md bg-stone-100 text-stone-700 border border-stone-300 text-[11px]">${this.escapeHtml(src.label)}: 0 mapped${capNote}</span>`
      })
      .join("")
  }

  renderSites(sites) {
    const L = window.L
    if (this.sitesLayerGroup) this.sitesLayerGroup.clearLayers()
    this.markerById = new Map()

    if (this.hasSitesCountBadgeTarget) {
      this.sitesCountBadgeTarget.textContent = `${sites.length} site${sites.length === 1 ? "" : "s"} within ${this.radiusKmValue} km`
    }

    if (L && this.sitesLayerGroup) {
      sites.forEach((site) => {
        if (typeof site.latitude !== "number" || typeof site.longitude !== "number") return

        const isDanger = site.severity === "danger"
        const marker = L.circleMarker([site.latitude, site.longitude], {
          radius: isDanger ? 7.5 : 6,
          color: isDanger ? "#7F1D1D" : "#78350F",
          weight: 2,
          fillColor: isDanger ? "#DC2626" : "#D97706",
          fillOpacity: 0.9
        })

        const extLink = this.safeUrl(site.external_url)
        const linkHtml = extLink
          ? `<a href="${this.escapeHtml(extLink)}" target="_blank" rel="noopener noreferrer" style="display:inline-block;margin-top:6px;font-size:11px;font-weight:600;color:#1E4E79;">Source record ↗</a>`
          : ""

        marker.bindPopup(`
          <div style="font-family: ui-sans-serif, system-ui, sans-serif; min-width: 190px; max-width: 260px;">
            <div style="font-weight: 700; color: #1c1917; font-size: 13px;">${this.escapeHtml(site.name)}</div>
            <div style="font-size: 11px; color: #991b1b; font-weight: 600; margin-top: 2px;">${this.escapeHtml(site.category_label)} · ${this.escapeHtml(site.source_label)}</div>
            <div style="font-size: 11px; color: #57534e; margin-top: 4px;">Distance: ${this.escapeHtml(site.distance_km)} km</div>
            ${site.details ? `<div style="font-size: 11px; color: #44403c; margin-top: 3px;">${this.escapeHtml(site.details)}</div>` : ""}
            ${site.status ? `<div style="font-size: 11px; color: #44403c; margin-top: 2px;">Status: ${this.escapeHtml(site.status)}</div>` : ""}
            ${linkHtml}
          </div>
        `)

        marker.addTo(this.sitesLayerGroup)
        this.markerById.set(site.id, { marker, latlng: [site.latitude, site.longitude] })
      })
    }

    if (!this.hasSitesListTarget) return

    if (!sites.length) {
      this.sitesListTarget.innerHTML = `
        <div class="rounded-xl border border-amber-300 bg-amber-50/70 p-4 text-xs text-amber-950 space-y-1.5">
          <p class="font-bold">0 documented cleanup/industrial sites returned within ${this.escapeHtml(this.radiusKmValue)} km.</p>
          <p class="leading-relaxed">
            <strong>Do NOT treat this as a clean bill of health.</strong> Public registries miss residential lead paint, roadside leaded-gasoline fallout,
            old orchard pesticides, undocumented fill, and natural heavy metals. Laboratory trace-metal testing is still required before food-contact use.
          </p>
        </div>
      `
      return
    }

    this.sitesListTarget.innerHTML = sites
      .map((site) => {
        const isDanger = site.severity === "danger"
        const badgeCls = isDanger ? "bg-red-700 text-white" : "bg-amber-600 text-white"
        const extLink = this.safeUrl(site.external_url)
        return `
          <div class="p-3.5 space-y-1.5 bg-white">
            <div class="flex flex-wrap items-start justify-between gap-2">
              <div class="space-y-0.5">
                <div class="flex flex-wrap items-center gap-1.5">
                  <span class="px-1.5 py-0.5 rounded text-[10px] font-bold uppercase tracking-wider ${badgeCls}">${this.escapeHtml(site.category_label)}</span>
                  <span class="px-1.5 py-0.5 rounded text-[10px] font-semibold bg-stone-100 text-stone-700 border border-stone-200">${this.escapeHtml(site.source_label)}</span>
                </div>
                <div class="text-xs sm:text-sm font-bold text-stone-900 pt-0.5">${this.escapeHtml(site.name)}</div>
                ${site.details || site.status ? `<div class="text-[11px] text-stone-600">${this.escapeHtml([site.details, site.status].filter(Boolean).join(" · "))}</div>` : ""}
              </div>
              <div class="flex items-center gap-1.5 shrink-0">
                <span class="font-mono text-[11px] font-semibold px-2 py-0.5 rounded bg-[#FAF7F2] border border-[#E8DFD0] text-stone-700">${this.escapeHtml(site.distance_km)} km</span>
                <button
                  type="button"
                  data-action="click->safety-map#focusSite"
                  data-safety-map-site-id-param="${this.escapeHtml(site.id)}"
                  class="px-2 py-1 rounded-lg bg-[#FAF7F2] hover:bg-amber-100 border border-[#D6C7B2] text-[11px] font-semibold text-stone-800 cursor-pointer"
                >Focus</button>
                ${extLink ? `<a href="${this.escapeHtml(extLink)}" target="_blank" rel="noopener noreferrer" class="px-2 py-1 rounded-lg bg-white hover:bg-stone-100 border border-[#D6C7B2] text-[11px] font-semibold text-[#1E4E79]">Record ↗</a>` : ""}
              </div>
            </div>
          </div>
        `
      })
      .join("")
  }

  renderMineralOccurrences(occurrences) {
    const L = window.L
    if (!L || !this.mineralsLayerGroup) return

    this.mineralsLayerGroup.clearLayers()
    occurrences.forEach((occ) => {
      if (typeof occ.latitude !== "number" || typeof occ.longitude !== "number") return

      const marker = L.circleMarker([occ.latitude, occ.longitude], {
        radius: 5,
        color: "#1E4E79",
        weight: 1.5,
        fillColor: "#3B82F6",
        fillOpacity: 0.75
      })

      const commodities = Array.isArray(occ.commodities) ? occ.commodities.join(", ") : ""
      marker.bindPopup(`
        <div style="font-family: ui-sans-serif, system-ui, sans-serif; min-width: 170px;">
          <div style="font-weight: 700; color: #1c1917; font-size: 12px;">${this.escapeHtml(occ.name)}</div>
          <div style="font-size: 11px; color: #1E4E79;">${this.escapeHtml(occ.source)}</div>
          ${commodities ? `<div style="font-size: 11px; color: #44403c; margin-top: 3px;">${this.escapeHtml(commodities)}</div>` : ""}
        </div>
      `)
      marker.addTo(this.mineralsLayerGroup)
    })
  }

  renderEjPanel(ej) {
    if (!this.hasEjPanelTarget) return

    if (!ej) {
      this.ejPanelTarget.innerHTML = '<p class="text-xs text-stone-600">No Environmental Justice data returned.</p>'
      return
    }

    const portalUrl = this.safeUrl(ej.portal_url)
    const reportUrl = this.safeUrl(ej.report_url)
    const linksHtml = [
      portalUrl ? `<a href="${this.escapeHtml(portalUrl)}" target="_blank" rel="noopener noreferrer" class="text-[11px] font-semibold text-[#1E4E79] hover:underline">Open PEDP EJScreen Mirror ↗</a>` : "",
      reportUrl ? `<a href="${this.escapeHtml(reportUrl)}" target="_blank" rel="noopener noreferrer" class="text-[11px] font-semibold text-[#1E4E79] hover:underline">Full PEDP EJAM Buffer Report ↗</a>` : ""
    ].filter(Boolean).join(' <span class="text-stone-400">·</span> ')

    if (ej.status !== "ok") {
      this.ejPanelTarget.innerHTML = `
        <div class="rounded-xl border border-[#E8DFD0] bg-[#FAF7F2] p-4 space-y-2 text-xs text-stone-700">
          <p>${this.escapeHtml(ej.message)}</p>
          ${linksHtml ? `<div class="pt-1">${linksHtml}</div>` : ""}
        </div>
      `
      return
    }

    const rowsHtml = (ej.indicators || [])
      .map((ind) => {
        const pct = ind.us_percentile
        const barWidth = Number.isFinite(pct) ? pct : 0
        const barColor = ind.elevated ? "bg-red-600" : "bg-[#1E4E79]"
        const badge = ind.elevated
          ? '<span class="px-1.5 py-0.5 rounded text-[10px] font-bold bg-red-700 text-white">ELEVATED</span>'
          : ""

        return `
          <div class="p-3 rounded-xl border ${ind.elevated ? "border-red-300 bg-red-50/60" : "border-[#E8DFD0] bg-white"} space-y-1.5">
            <div class="flex flex-wrap items-center justify-between gap-2">
              <div class="flex items-center gap-1.5">
                <span class="text-xs font-bold text-stone-900">${this.escapeHtml(ind.label)}</span>
                ${badge}
              </div>
              <span class="font-mono text-[11px] font-semibold text-stone-800">
                ${Number.isFinite(pct) ? `${pct}th US %ile` : this.escapeHtml(ind.display_value)}
              </span>
            </div>
            <div class="w-full h-2 rounded-full bg-stone-200 overflow-hidden">
              <div class="h-full rounded-full ${barColor}" style="width: ${barWidth}%"></div>
            </div>
            <p class="text-[11px] text-stone-600">${this.escapeHtml(ind.ceramic_relevance)}</p>
          </div>
        `
      })
      .join("")

    this.ejPanelTarget.innerHTML = `
      <div class="space-y-3">
        <p class="text-xs text-stone-700 leading-relaxed">${this.escapeHtml(ej.message)}</p>
        <div class="space-y-2">${rowsHtml}</div>
        ${linksHtml ? `<div class="pt-1 flex flex-wrap items-center gap-2">${linksHtml}</div>` : ""}
      </div>
    `
  }

  renderAlerts(alerts) {
    if (!this.hasAlertsPanelTarget) return

    if (!alerts.length) {
      this.alertsPanelTarget.innerHTML = ""
      return
    }

    this.alertsPanelTarget.innerHTML = alerts
      .map((alert) => {
        const isDanger = alert.severity === "danger"
        const cardCls = isDanger ? "border-red-300 bg-red-50/90 text-red-950" : "border-amber-300 bg-amber-50/90 text-amber-950"
        const badgeCls = isDanger ? "bg-red-700 text-white" : "bg-amber-600 text-white"
        const label = isDanger ? "Stop / High Hazard" : "Caution"

        return `
          <article class="rounded-xl border px-4 py-3 space-y-1.5 ${cardCls}">
            <div class="flex flex-wrap items-center gap-2">
              <span class="px-2 py-0.5 rounded-md text-[10px] font-bold uppercase tracking-wider ${badgeCls}">${label}</span>
              <span class="px-2 py-0.5 rounded-md text-[10px] font-semibold bg-white/80 text-stone-700 border border-stone-300/70">${this.escapeHtml(alert.category)}</span>
              <h3 class="text-xs sm:text-sm font-bold text-stone-950">${this.escapeHtml(alert.title)}</h3>
            </div>
            <p class="text-xs leading-relaxed text-stone-800">${this.escapeHtml(alert.detail)}</p>
            <p class="text-xs leading-relaxed text-stone-700"><strong class="text-stone-900">What to do:</strong> ${this.escapeHtml(alert.action)}</p>
          </article>
        `
      })
      .join("")
  }

  focusSite(event) {
    const id = event.params.siteId
    const entry = this.markerById?.get(id)
    if (!entry || !this.map) return

    this.map.setView(entry.latlng, Math.max(this.map.getZoom(), 14), { animate: true })
    entry.marker.openPopup()
    if (this.hasCanvasTarget) {
      this.canvasTarget.scrollIntoView({ behavior: "smooth", block: "nearest" })
    }
  }

  safeUrl(raw) {
    if (!raw || typeof raw !== "string") return null
    const trimmed = raw.trim()
    return /^https?:\/\//i.test(trimmed) ? trimmed : null
  }

  escapeHtml(text) {
    const div = document.createElement("div")
    div.textContent = String(text ?? "")
    return div.innerHTML
  }
}
