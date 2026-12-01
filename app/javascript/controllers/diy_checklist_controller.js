import { Controller } from "@hotwired/stimulus"

// Tracks DIY physical check progress and computes physical Archimedes Specific Gravity
// (bulk density only — does not infer oxide chemistry).
export default class extends Controller {
  static targets = ["checkbox", "progressLabel", "sgDry", "sgWater", "sgReadout"]
  static values = { total: { type: Number, default: 0 } }

  connect() {
    this.updateProgress()
  }

  updateProgress() {
    if (!this.hasProgressLabelTarget) return

    const total = this.checkboxTargets.length || this.totalValue
    const checked = this.checkboxTargets.filter((cb) => cb.checked).length
    this.progressLabelTarget.textContent = `${checked} / ${total} checked`
  }

  calculateSg() {
    if (!this.hasSgDryTarget || !this.hasSgWaterTarget || !this.hasSgReadoutTarget) return

    const dry = Number.parseFloat(this.sgDryTarget.value)
    const displaced = Number.parseFloat(this.sgWaterTarget.value)

    if (!Number.isFinite(dry) || !Number.isFinite(displaced) || dry <= 0 || displaced <= 0) {
      this.sgReadoutTarget.textContent = "Enter W_dry & W_displaced (tared water cup)"
      this.sgReadoutTarget.className = "font-mono text-xs font-semibold text-[#1E4E79]"
      return
    }

    const sg = dry / displaced
    if (!Number.isFinite(sg) || sg <= 0 || sg > 22) {
      this.sgReadoutTarget.textContent = "Check weights (tared cup reading should reflect displaced water volume)"
      this.sgReadoutTarget.className = "font-mono text-xs font-semibold text-amber-800"
      return
    }

    if (sg <= 1.0) {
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
  }
}
