import { Controller } from "@hotwired/stimulus"

// Multi-cone SHAB (Shrinkage & ASTM C373 Boiling Absorption) calculator + log.
// Persists rows locally in browser localStorage (no account required).
export default class extends Controller {
  static targets = [
    "sampleName",
    "cone",
    "lWet",
    "lDry",
    "lFired",
    "wDry",
    "wSat",
    "liveSummary",
    "tbody",
    "emptyState"
  ]

  static STORAGE_KEY = "dci_tailor:shab_log:v1"

  connect() {
    this.rows = this.loadRows()
    this.updateLivePreview()
    this.renderTable()
  }

  updateLivePreview() {
    if (!this.hasLiveSummaryTarget) return

    const metrics = this.computeMetrics({
      lWet: parseFloat(this.lWetTarget?.value),
      lDry: parseFloat(this.lDryTarget?.value),
      lFired: parseFloat(this.lFiredTarget?.value),
      wDry: parseFloat(this.wDryTarget?.value),
      wSat: parseFloat(this.wSatTarget?.value)
    })

    const parts = []
    if (metrics.dryPct !== null) parts.push(`Dry Shrink: ${metrics.dryPct.toFixed(1)}%`)
    if (metrics.firePct !== null) parts.push(`Fire Shrink: ${metrics.firePct.toFixed(1)}%`)
    if (metrics.totalPct !== null) parts.push(`Total Shrink: ${metrics.totalPct.toFixed(1)}%`)
    if (metrics.absPct !== null) parts.push(`Boiling Abs (C373): ${metrics.absPct.toFixed(2)}% (${metrics.clayClass})`)

    this.liveSummaryTarget.textContent = parts.length
      ? parts.join(" · ")
      : "Enter 100 mm bar lengths & dry/boiled weights to calculate SHAB metrics"
  }

  addRow(event) {
    event.preventDefault()
    const entry = {
      id: Date.now().toString(36),
      sample: (this.sampleNameTarget?.value || "").trim() || "Wild Clay Test Bar",
      cone: (this.coneTarget?.value || "").trim() || "Cone 6",
      lWet: parseFloat(this.lWetTarget?.value) || 100,
      lDry: this.parseOptional(this.lDryTarget?.value),
      lFired: this.parseOptional(this.lFiredTarget?.value),
      wDry: this.parseOptional(this.wDryTarget?.value),
      wSat: this.parseOptional(this.wSatTarget?.value)
    }

    this.rows.unshift(entry)
    this.saveRows()
    this.renderTable()
  }

  removeRow(event) {
    const id = event.params.id
    this.rows = this.rows.filter((r) => r.id !== id)
    this.saveRows()
    this.renderTable()
  }

  clearAll() {
    this.rows = []
    this.saveRows()
    this.renderTable()
  }

  printSheet() {
    window.print()
  }

  computeMetrics({ lWet, lDry, lFired, wDry, wSat }) {
    const dryPct = Number.isFinite(lWet) && lWet > 0 && Number.isFinite(lDry) && lDry > 0 && lDry <= lWet
      ? ((lWet - lDry) / lWet) * 100
      : null
    const firePct = Number.isFinite(lDry) && lDry > 0 && Number.isFinite(lFired) && lFired > 0 && lFired <= lDry
      ? ((lDry - lFired) / lDry) * 100
      : null
    const totalPct = Number.isFinite(lWet) && lWet > 0 && Number.isFinite(lFired) && lFired > 0 && lFired <= lWet
      ? ((lWet - lFired) / lWet) * 100
      : null
    const absPct = Number.isFinite(wDry) && wDry > 0 && Number.isFinite(wSat) && wSat >= wDry
      ? ((wSat - wDry) / wDry) * 100
      : null

    let clayClass = "—"
    if (absPct !== null) {
      if (absPct < 1.0) clayClass = "Tight Vitreous Stoneware (<1%)"
      else if (absPct <= 2.0) clayClass = "Functional Stoneware (<2%)"
      else if (absPct <= 5.0) clayClass = "Mid-Vitreous / Porous (2–5%)"
      else if (absPct <= 15.0) clayClass = "Earthenware (5–15%)"
      else clayClass = "Very Porous / Open (>15%)"
    }

    return { dryPct, firePct, totalPct, absPct, clayClass }
  }

  renderTable() {
    if (!this.hasTbodyTarget) return

    if (!this.rows.length) {
      this.tbodyTarget.innerHTML = ""
      if (this.hasEmptyStateTarget) this.emptyStateTarget.classList.remove("hidden")
      return
    }

    if (this.hasEmptyStateTarget) this.emptyStateTarget.classList.add("hidden")

    this.tbodyTarget.innerHTML = this.rows
      .map((row) => {
        const m = this.computeMetrics(row)
        const fmt = (v, d = 1) => (v === null ? "—" : `${v.toFixed(d)}%`)
        const dryWarn = m.dryPct !== null && m.dryPct > 8.0 ? 'text-amber-800 font-bold' : ''
        return `
          <tr class="border-b border-[#E8DFD0] text-xs">
            <td class="py-2 pr-3 font-semibold text-stone-900">${this.escapeHtml(row.sample)}</td>
            <td class="py-2 pr-3 font-mono text-stone-700">${this.escapeHtml(row.cone)}</td>
            <td class="py-2 pr-3 font-mono tabular-nums ${dryWarn}">${fmt(m.dryPct)}</td>
            <td class="py-2 pr-3 font-mono tabular-nums">${fmt(m.firePct)}</td>
            <td class="py-2 pr-3 font-mono tabular-nums font-semibold">${fmt(m.totalPct)}</td>
            <td class="py-2 pr-3 font-mono tabular-nums font-semibold">${fmt(m.absPct, 2)}</td>
            <td class="py-2 pr-3 text-stone-700">${this.escapeHtml(m.clayClass)}</td>
            <td class="py-2 text-right print-hidden">
              <button
                type="button"
                data-action="click->shab-calculator#removeRow"
                data-shab-calculator-id-param="${this.escapeHtml(row.id)}"
                class="text-[11px] font-semibold text-red-700 hover:underline cursor-pointer"
              >Remove</button>
            </td>
          </tr>
        `
      })
      .join("")
  }

  parseOptional(val) {
    const n = parseFloat(val)
    return Number.isFinite(n) && n > 0 ? n : null
  }

  loadRows() {
    try {
      const raw = window.localStorage.getItem(this.constructor.STORAGE_KEY)
      const parsed = raw ? JSON.parse(raw) : []
      return Array.isArray(parsed) ? parsed : []
    } catch (_err) {
      return []
    }
  }

  saveRows() {
    try {
      window.localStorage.setItem(this.constructor.STORAGE_KEY, JSON.stringify(this.rows))
    } catch (_err) {
      // ignore storage quota errors
    }
  }

  escapeHtml(val) {
    return String(val ?? "")
      .replace(/&/g, "&amp;")
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;")
      .replace(/"/g, "&quot;")
  }
}
