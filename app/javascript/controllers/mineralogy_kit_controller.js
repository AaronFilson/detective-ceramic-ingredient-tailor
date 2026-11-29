import { Controller } from "@hotwired/stimulus"

// Powers the 30-second studio-scale Archimedes Specific Gravity (SG) calculator:
//   SG = W_dry / (W_dry - W_submerged)
// and displays immediate determinative mineral-family & heavy-spar hazard feedback.
export default class extends Controller {
  static targets = ["dryWeight", "submergedWeight", "sgInput", "sgReadout"]

  connect() {
    this.updateHintFromInput()
  }

  calculateSg() {
    if (!this.hasDryWeightTarget || !this.hasSubmergedWeightTarget || !this.hasSgInputTarget) return

    const dry = parseFloat(this.dryWeightTarget.value)
    const sub = parseFloat(this.submergedWeightTarget.value)
    if (!Number.isFinite(dry) || !Number.isFinite(sub) || dry <= 0 || sub < 0 || sub >= dry) {
      if (this.hasSgReadoutTarget) {
        this.sgReadoutTarget.textContent = "Enter W_dry > W_sub (g)"
      }
      return
    }

    const sg = dry / (dry - sub)
    if (sg >= 1.0 && sg <= 20.0) {
      this.sgInputTarget.value = sg.toFixed(2)
      this.renderHint(sg)
    }
  }

  updateHintFromInput() {
    if (!this.hasSgInputTarget) return
    const sg = parseFloat(this.sgInputTarget.value)
    if (Number.isFinite(sg) && sg > 0) {
      this.renderHint(sg)
    }
  }

  renderHint(sg) {
    if (!this.hasSgReadoutTarget) return

    let label = ""
    if (sg >= 4.05) {
      label = `SG ${sg.toFixed(2)} — HEAVY SPAR ALERT (Barite 4.48 / Witherite 4.30 / Pb-Sn >6.0)!`
    } else if (sg >= 3.13 && sg <= 3.24) {
      label = `SG ${sg.toFixed(2)} — Spodumene (3.18, H 6.5) or Fluorite (3.18, H 4)`
    } else if (sg >= 2.92 && sg < 3.13) {
      label = `SG ${sg.toFixed(2)} — Dense Mafic Basalt / Gabbro / Wollastonite (~2.9–3.05)`
    } else if (sg >= 2.80 && sg < 2.92) {
      label = `SG ${sg.toFixed(2)} — Dolomite (2.85) / Muscovite-Talc (2.8)`
    } else if (sg >= 2.68 && sg < 2.80) {
      label = `SG ${sg.toFixed(2)} — Calcite / Limestone (2.71)`
    } else if (sg >= 2.52 && sg < 2.68) {
      label = `SG ${sg.toFixed(2)} — K-Feldspar (2.56) / Plagioclase (2.62) / Quartz (2.65)`
    } else if (sg <= 2.48) {
      label = `SG ${sg.toFixed(2)} — Volcanic Glass / Obsidian / Perlite / Petalite (~2.40)`
    } else {
      label = `SG ${sg.toFixed(2)}`
    }
    this.sgReadoutTarget.textContent = label
  }
}
