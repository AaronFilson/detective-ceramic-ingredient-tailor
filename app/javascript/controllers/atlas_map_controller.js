import { Controller } from "@hotwired/stimulus"

// Renders interactive Spatial Atlas markers + ~2 km privacy halos for fuzzed dig sites.
export default class extends Controller {
  static targets = ["canvas"]
  static values = {
    markers: Array
  }

  connect() {
    if (!window.L || !this.hasCanvasTarget) return

    this.map = window.L.map(this.canvasTarget, {
      scrollWheelZoom: true
    }).setView([47.2529, -122.4443], 6)

    window.L.tileLayer("https://{s}.tile.openstreetmap.org/{z}/{x}/{y}.png", {
      maxZoom: 18,
      attribution: "&copy; OpenStreetMap contributors"
    }).addTo(this.map)

    this.layerGroup = window.L.layerGroup().addTo(this.map)
    this.renderMarkers()
  }

  disconnect() {
    if (this.map) {
      this.map.remove()
      this.map = null
    }
  }

  focusAssay(event) {
    const id = Number(event.currentTarget.dataset.assayId)
    const entry = this.markerById?.get(id)
    if (!entry || !this.map) return

    this.map.setView(entry.latlng, Math.max(this.map.getZoom(), 10), { animate: true })
    entry.marker.openPopup()
  }

  renderMarkers() {
    if (!this.layerGroup) return
    this.layerGroup.clearLayers()
    this.markerById = new Map()

    const list = Array.isArray(this.markersValue) ? this.markersValue : []
    const bounds = []

    list.forEach((item) => {
      if (typeof item.lat !== "number" || typeof item.lng !== "number") return
      const latlng = [item.lat, item.lng]
      bounds.push(latlng)

      if (item.fuzzed) {
        window.L.circle(latlng, {
          radius: 2000,
          color: "#059669",
          weight: 1.5,
          dashArray: "4 4",
          fillColor: "#10B981",
          fillOpacity: 0.08
        }).addTo(this.layerGroup)
      }

      const marker = window.L.circleMarker(latlng, {
        radius: item.community ? 7 : 5.5,
        color: item.community ? "#065F46" : "#7C2D12",
        weight: 2,
        fillColor: item.community ? "#10B981" : "#C85A32",
        fillOpacity: 0.88
      })

      const privacyTag = item.fuzzed ? " · ~2 km Fuzzed" : " · Exact GPS"
      const popupHtml = `
        <div style="font-family: ui-sans-serif, system-ui, sans-serif; min-width: 190px;">
          <div style="font-weight: 700; color: #1c1917; font-size: 13px;">${this.escapeHtml(item.title || "Assay")}</div>
          <div style="font-size: 11px; color: #57534e; margin-top: 2px;">${this.escapeHtml(item.source_label || item.source)}${privacyTag}</div>
          <div style="font-family: ui-monospace, monospace; font-size: 11px; color: #292524; margin-top: 6px;">
            SiO₂ ${item.sio2 ?? "—"}% · Al₂O₃ ${item.al2o3 ?? "—"}%<br>
            Fe₂O₃ ${item.fe2o3 ?? "—"}% · LOI ${item.loi ?? "—"}%
          </div>
          <a href="#atlas-assay-${item.id}" style="display:inline-block;margin-top:6px;font-size:11px;font-weight:600;color:#B84A27;">Jump to assay card ↓</a>
        </div>
      `
      marker.bindPopup(popupHtml)
      marker.addTo(this.layerGroup)
      this.markerById.set(item.id, { marker, latlng })
    })

    if (bounds.length > 1) {
      this.map.fitBounds(bounds, { padding: [28, 28], maxZoom: 11 })
    } else if (bounds.length === 1) {
      this.map.setView(bounds[0], 10)
    }
  }

  escapeHtml(text) {
    const div = document.createElement("div")
    div.textContent = String(text ?? "")
    return div.innerHTML
  }
}
