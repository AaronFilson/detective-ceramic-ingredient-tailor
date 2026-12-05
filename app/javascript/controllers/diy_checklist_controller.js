import { Controller } from "@hotwired/stimulus"

// Tracks DIY physical check progress in localStorage and computes Archimedes SG,
// drying shrinkage %, and fired total shrinkage / ASTM C373 boiling absorption %.
export default class extends Controller {
  static targets = [
    "checkbox",
    "progressLabel",
    "sgDry",
    "sgWater",
    "sgReadout",
    "dryWet",
    "dryDry",
    "dryReadout",
    "shabWet",
    "shabFired",
    "shabWDry",
    "shabWSat",
    "shabReadout"
  ]

  static values = {
    total: { type: Number, default: 0 },
    material: { type: String, default: "clay" },
    use: { type: String, default: "pottery" }
  }

  connect() {
    this.restoreState()
    this.updateProgress({ persist: false })
    this.calculateSg({ persist: false })
    this.calculateDryShrinkage({ persist: false })
    this.calculateShab({ persist: false })
  }

  storageKey() {
    return `dci_tailor:checklist:${this.materialValue}:${this.useValue}`
  }

  updateProgress(opts = {}) {
    if (this.hasProgressLabelTarget) {
      const total = this.checkboxTargets.length || this.totalValue
      const checked = this.checkboxTargets.filter((cb) => cb.checked).length
      this.progressLabelTarget.textContent = `${checked} / ${total} checked`
    }
    if (opts.persist !== false) this.persistState()
  }

  resetChecklist() {
    this.checkboxTargets.forEach((cb) => {
      cb.checked = false
    })
    if (this.hasSgDryTarget) this.sgDryTarget.value = ""
    if (this.hasSgWaterTarget) this.sgWaterTarget.value = ""
    if (this.hasDryWetTarget) this.dryWetTarget.value = "100"
    if (this.hasDryDryTarget) this.dryDryTarget.value = ""
    if (this.hasShabWetTarget) this.shabWetTarget.value = "100"
    if (this.hasShabFiredTarget) this.shabFiredTarget.value = ""
    if (this.hasShabWDryTarget) this.shabWDryTarget.value = ""
    if (this.hasShabWSatTarget) this.shabWSatTarget.value = ""

    try {
      window.localStorage.removeItem(this.storageKey())
    } catch (_err) {
      // ignore storage errors
    }

    this.updateProgress({ persist: false })
    this.calculateSg({ persist: false })
    this.calculateDryShrinkage({ persist: false })
    this.calculateShab({ persist: false })
  }

  printSheet() {
    window.print()
  }

  calculateSg(opts = {}) {
    if (!this.hasSgDryTarget || !this.hasSgWaterTarget || !this.hasSgReadoutTarget) return

    const dry = Number.parseFloat(this.sgDryTarget.value)
    const displaced = Number.parseFloat(this.sgWaterTarget.value)

    if (!Number.isFinite(dry) || !Number.isFinite(displaced) || dry <= 0 || displaced <= 0) {
      this.sgReadoutTarget.textContent = "Enter W_dry & W_displaced (tared water cup)"
      this.sgReadoutTarget.className = "font-mono text-xs font-semibold text-[#1E4E79]"
      if (opts.persist !== false) this.persistState()
      return
    }

    const sg = dry / displaced
    if (!Number.isFinite(sg) || sg <= 0 || sg > 22) {
      this.sgReadoutTarget.textContent = "Check weights (tared cup reading should reflect displaced water volume)"
      this.sgReadoutTarget.className = "font-mono text-xs font-semibold text-amber-800"
    } else if (sg <= 1.0) {
      this.sgReadoutTarget.textContent = `Bulk SG ${sg.toFixed(2)} — very porous / vesicular (pumice/scoria) or trapped air`
      this.sgReadoutTarget.className = "font-mono text-xs font-semibold text-[#1E4E79]"
    } else if (sg >= 4.0) {
      this.sgReadoutTarget.textContent = `SG ${sg.toFixed(2)} — HIGH DENSITY WARNING (≥ 4.0): possible toxic barite/witherite/cerussite/anglesite/galena!`
      this.sgReadoutTarget.className = "font-mono text-xs font-bold text-red-700"
    } else if (sg >= 2.85) {
      this.sgReadoutTarget.textContent = `Bulk SG ${sg.toFixed(2)} — dense mafic / heavy-mineral range (or minor heavy spar in host rock)`
      this.sgReadoutTarget.className = "font-mono text-xs font-semibold text-amber-900"
    } else {
      this.sgReadoutTarget.textContent = `Bulk SG ${sg.toFixed(2)} — common silicate / carbonate density range (verify no porous vesicles or minor toxic inclusions)`
      this.sgReadoutTarget.className = "font-mono text-xs font-semibold text-emerald-800"
    }

    if (opts.persist !== false) this.persistState()
  }

  calculateDryShrinkage(opts = {}) {
    if (!this.hasDryWetTarget || !this.hasDryDryTarget || !this.hasDryReadoutTarget) return

    const wet = Number.parseFloat(this.dryWetTarget.value)
    const dry = Number.parseFloat(this.dryDryTarget.value)

    if (!Number.isFinite(wet) || !Number.isFinite(dry) || wet <= 0 || dry <= 0 || dry > wet) {
      this.dryReadoutTarget.textContent = "Enter wet & bone-dry gauge lengths (mm)"
      this.dryReadoutTarget.className = "font-mono text-xs font-semibold text-[#1E4E79]"
      if (opts.persist !== false) this.persistState()
      return
    }

    const pct = ((wet - dry) / wet) * 100
    if (pct >= 8.0) {
      this.dryReadoutTarget.textContent = `Drying Shrinkage ${pct.toFixed(1)}% — High cracking/warping risk (>8%); test 15–30% sand/grog temper`
      this.dryReadoutTarget.className = "font-mono text-xs font-semibold text-amber-900"
    } else {
      this.dryReadoutTarget.textContent = `Drying Shrinkage ${pct.toFixed(1)}% — Typical safe drying range (<8%)`
      this.dryReadoutTarget.className = "font-mono text-xs font-semibold text-emerald-800"
    }

    if (opts.persist !== false) this.persistState()
  }

  calculateShab(opts = {}) {
    if (!this.hasShabReadoutTarget) return

    const wet = this.hasShabWetTarget ? Number.parseFloat(this.shabWetTarget.value) : NaN
    const fired = this.hasShabFiredTarget ? Number.parseFloat(this.shabFiredTarget.value) : NaN
    const wDry = this.hasShabWDryTarget ? Number.parseFloat(this.shabWDryTarget.value) : NaN
    const wSat = this.hasShabWSatTarget ? Number.parseFloat(this.shabWSatTarget.value) : NaN

    const parts = []
    if (Number.isFinite(wet) && wet > 0 && Number.isFinite(fired) && fired > 0 && fired <= wet) {
      const total = ((wet - fired) / wet) * 100
      parts.push(`Total Shrinkage: ${total.toFixed(1)}%`)
    }
    if (Number.isFinite(wDry) && wDry > 0 && Number.isFinite(wSat) && wSat >= wDry) {
      const abs = ((wSat - wDry) / wDry) * 100
      let label = "Porous Earthenware"
      if (abs < 1.0) label = "Tight Stoneware (<1%)"
      else if (abs <= 2.0) label = "Functional Stoneware (<2%)"
      else if (abs <= 5.0) label = "Mid-Vitreous (2–5%)"
      else if (abs <= 15.0) label = "Earthenware (5–15%)"
      parts.push(`Boiling Abs: ${abs.toFixed(2)}% (${label})`)
    }

    this.shabReadoutTarget.textContent = parts.length
      ? parts.join(" · ")
      : "Enter L_wet, L_fired & dry/boiled weights"

    if (opts.persist !== false) this.persistState()
  }

  persistState() {
    try {
      const checkedIds = this.checkboxTargets.filter((cb) => cb.checked).map((cb) => cb.dataset.checkId).filter(Boolean)
      const payload = {
        checkedIds,
        sgDry: this.hasSgDryTarget ? this.sgDryTarget.value : "",
        sgWater: this.hasSgWaterTarget ? this.sgWaterTarget.value : "",
        dryWet: this.hasDryWetTarget ? this.dryWetTarget.value : "",
        dryDry: this.hasDryDryTarget ? this.dryDryTarget.value : "",
        shabWet: this.hasShabWetTarget ? this.shabWetTarget.value : "",
        shabFired: this.hasShabFiredTarget ? this.shabFiredTarget.value : "",
        shabWDry: this.hasShabWDryTarget ? this.shabWDryTarget.value : "",
        shabWSat: this.hasShabWSatTarget ? this.shabWSatTarget.value : ""
      }
      window.localStorage.setItem(this.storageKey(), JSON.stringify(payload))
    } catch (_err) {
      // ignore storage quota errors
    }
  }

  restoreState() {
    try {
      const raw = window.localStorage.getItem(this.storageKey())
      if (!raw) return
      const data = JSON.parse(raw)
      if (!data || typeof data !== "object") return

      const checked = new Set(Array.isArray(data.checkedIds) ? data.checkedIds : [])
      this.checkboxTargets.forEach((cb) => {
        if (cb.dataset.checkId && checked.has(cb.dataset.checkId)) {
          cb.checked = true
        }
      })

      if (this.hasSgDryTarget && data.sgDry) this.sgDryTarget.value = data.sgDry
      if (this.hasSgWaterTarget && data.sgWater) this.sgWaterTarget.value = data.sgWater
      if (this.hasDryWetTarget && data.dryWet) this.dryWetTarget.value = data.dryWet
      if (this.hasDryDryTarget && data.dryDry) this.dryDryTarget.value = data.dryDry
      if (this.hasShabWetTarget && data.shabWet) this.shabWetTarget.value = data.shabWet
      if (this.hasShabFiredTarget && data.shabFired) this.shabFiredTarget.value = data.shabFired
      if (this.hasShabWDryTarget && data.shabWDry) this.shabWDryTarget.value = data.shabWDry
      if (this.hasShabWSatTarget && data.shabWSat) this.shabWSatTarget.value = data.shabWSat
    } catch (_err) {
      // ignore invalid JSON
    }
  }
}
