import { Controller } from "@hotwired/stimulus"

// Reusable location picker: curated global city/region search, smart lat/lng paste,
// browser GPS geolocation, and optional live OpenStreetMap Nominatim place search.
export default class extends Controller {
  static targets = [
    "queryInput",
    "latInput",
    "lngInput",
    "keyInput",
    "labelInput",
    "dropdown",
    "resultsList",
    "statusMessage",
    "clearButton"
  ]

  static values = {
    locations: { type: Array, default: [] },
    searchUrl: String
  }

  connect() {
    this.handleOutsideClick = (event) => {
      if (!this.element.contains(event.target)) {
        this.closeList()
      }
    }
    document.addEventListener("click", this.handleOutsideClick)
  }

  disconnect() {
    document.removeEventListener("click", this.handleOutsideClick)
  }

  openList() {
    this.filterLocations()
  }

  closeList() {
    if (this.hasDropdownTarget) {
      this.dropdownTarget.classList.add("hidden")
    }
  }

  filterLocations() {
    if (!this.hasQueryInputTarget || !this.hasResultsListTarget || !this.hasDropdownTarget) return

    const raw = this.queryInputTarget.value.trim()

    // Allow pasting "45.5152, -122.6784" directly into the search input.
    const parsedCoords = this.parseCoordinates(raw)
    if (parsedCoords) {
      this.applyCoordinates(parsedCoords[0], parsedCoords[1], `${parsedCoords[0]}, ${parsedCoords[1]}`, "")
      this.closeList()
      return
    }

    // Clear stale key when user types a new query
    if (this.hasKeyInputTarget && raw !== this.labelInputTarget?.value) {
      this.keyInputTarget.value = ""
    }

    const q = raw.toLowerCase()
    const tokens = q ? q.split(/\s+/) : []
    const matches = this.locationsValue
      .filter((entry) => {
        if (!tokens.length) return true
        const hay = `${entry.name} ${entry.region || ""} ${entry.country || ""}`.toLowerCase()
        return tokens.every((t) => hay.includes(t))
      })
      .slice(0, 12)

    this.renderEntries(matches)
    this.dropdownTarget.classList.remove("hidden")
    this.toggleClearButton()
  }

  async searchRemote() {
    if (!this.hasQueryInputTarget || !this.searchUrlValue) return

    const q = this.queryInputTarget.value.trim()
    if (q.length < 2) {
      this.showStatus("Type at least 2 characters before searching worldwide places.")
      return
    }

    this.showStatus("Searching worldwide places…")
    try {
      const url = new URL(this.searchUrlValue, window.location.origin)
      url.searchParams.set("q", q)
      url.searchParams.set("remote", "1")
      const response = await fetch(url.toString(), { headers: { Accept: "application/json" } })
      if (!response.ok) throw new Error(`HTTP ${response.status}`)

      const data = await response.json()
      const entries = Array.isArray(data.results) ? data.results : []
      this.renderEntries(entries)
      this.dropdownTarget.classList.remove("hidden")
      this.showStatus(entries.length ? `Found ${entries.length} matching place(s).` : "No matching places found; try coordinates or a nearby city.")
    } catch (_err) {
      this.showStatus("Worldwide place search is currently unavailable — choose from the list or enter lat/lng.")
    }
  }

  useGps() {
    if (!navigator.geolocation) {
      this.showStatus("Browser GPS is not available here — search a city or enter lat/lng manually.")
      return
    }

    this.showStatus("Requesting GPS coordinates…")
    navigator.geolocation.getCurrentPosition(
      (position) => {
        const lat = Number(position.coords.latitude.toFixed(5))
        const lng = Number(position.coords.longitude.toFixed(5))
        const label = `My GPS (${lat.toFixed(4)}, ${lng.toFixed(4)})`
        this.applyCoordinates(lat, lng, label, "")
        if (this.hasQueryInputTarget) this.queryInputTarget.value = label
        this.closeList()
        this.showStatus(`GPS pin set to ${lat.toFixed(4)}, ${lng.toFixed(4)}.`)
      },
      () => {
        this.showStatus("Could not read GPS location — pick a city from the list or enter lat/lng.")
      },
      { enableHighAccuracy: false, timeout: 8000 }
    )
  }

  manualCoordChanged() {
    if (!this.hasLatInputTarget || !this.hasLngInputTarget) return

    const lat = Number.parseFloat(this.latInputTarget.value)
    const lng = Number.parseFloat(this.lngInputTarget.value)
    if (Number.isFinite(lat) && Number.isFinite(lng) && lat >= -90 && lat <= 90 && lng >= -180 && lng <= 180) {
      const label = `${lat.toFixed(4)}, ${lng.toFixed(4)}`
      if (this.hasKeyInputTarget) this.keyInputTarget.value = ""
      if (this.hasLabelInputTarget) this.labelInputTarget.value = label
      if (this.hasQueryInputTarget) this.queryInputTarget.value = label
    }
    this.toggleClearButton()
  }

  clearLocation() {
    if (this.hasQueryInputTarget) this.queryInputTarget.value = ""
    if (this.hasLatInputTarget) this.latInputTarget.value = ""
    if (this.hasLngInputTarget) this.lngInputTarget.value = ""
    if (this.hasKeyInputTarget) this.keyInputTarget.value = ""
    if (this.hasLabelInputTarget) this.labelInputTarget.value = ""
    this.closeList()
    this.hideStatus()
    this.toggleClearButton()
  }

  selectEntry(event) {
    const btn = event.currentTarget
    const lat = Number.parseFloat(btn.dataset.lat)
    const lng = Number.parseFloat(btn.dataset.lng)
    const label = btn.dataset.label || ""
    const key = btn.dataset.key || ""

    this.applyCoordinates(lat, lng, label, key)
    if (this.hasQueryInputTarget) this.queryInputTarget.value = label
    this.closeList()
    this.hideStatus()
  }

  renderEntries(entries) {
    this.resultsListTarget.innerHTML = ""
    if (!entries.length) {
      const empty = document.createElement("div")
      empty.className = "px-3.5 py-2.5 text-xs text-stone-500"
      empty.textContent = "No cities in quick list matched — click 'Search worldwide places' below or paste lat, lng."
      this.resultsListTarget.appendChild(empty)
      return
    }

    entries.forEach((entry) => {
      const button = document.createElement("button")
      button.type = "button"
      button.setAttribute("role", "option")
      button.className = "w-full text-left px-3.5 py-2 hover:bg-[#FAF7F2] flex items-center justify-between gap-2 text-xs transition-colors cursor-pointer"
      button.dataset.action = "click->location-picker#selectEntry"
      button.dataset.lat = entry.lat
      button.dataset.lng = entry.lng
      button.dataset.key = entry.source === "curated" || !entry.source ? (entry.key || "") : ""
      const label = entry.display_label || [entry.name, entry.region, entry.country].filter(Boolean).join(", ")
      button.dataset.label = label

      const left = document.createElement("span")
      left.className = "font-medium text-stone-900 truncate"
      left.textContent = label

      const right = document.createElement("span")
      right.className = "font-mono text-[10px] text-stone-500 shrink-0 tabular-nums"
      right.textContent = `${Number(entry.lat).toFixed(2)}, ${Number(entry.lng).toFixed(2)}`

      button.appendChild(left)
      button.appendChild(right)
      this.resultsListTarget.appendChild(button)
    })
  }

  applyCoordinates(lat, lng, label, key) {
    if (this.hasLatInputTarget) this.latInputTarget.value = lat
    if (this.hasLngInputTarget) this.lngInputTarget.value = lng
    if (this.hasLabelInputTarget) this.labelInputTarget.value = label
    if (this.hasKeyInputTarget) this.keyInputTarget.value = key
    this.toggleClearButton()
  }

  parseCoordinates(raw) {
    const match = raw.match(/^(-?\d+(?:\.\d+)?)\s*[,;\s]\s*(-?\d+(?:\.\d+)?)$/)
    if (!match) return null

    const lat = Number.parseFloat(match[1])
    const lng = Number.parseFloat(match[2])
    if (!Number.isFinite(lat) || !Number.isFinite(lng)) return null
    if (lat < -90 || lat > 90 || lng < -180 || lng > 180) return null

    return [Number(lat.toFixed(5)), Number(lng.toFixed(5))]
  }

  toggleClearButton() {
    if (!this.hasClearButtonTarget) return

    const hasValue = Boolean(
      this.queryInputTarget?.value.trim() ||
      this.latInputTarget?.value.trim() ||
      this.lngInputTarget?.value.trim()
    )
    this.clearButtonTarget.classList.toggle("hidden", !hasValue)
  }

  showStatus(text) {
    if (!this.hasStatusMessageTarget) return
    this.statusMessageTarget.textContent = text
    this.statusMessageTarget.classList.remove("hidden")
  }

  hideStatus() {
    if (!this.hasStatusMessageTarget) return
    this.statusMessageTarget.classList.add("hidden")
  }
}
