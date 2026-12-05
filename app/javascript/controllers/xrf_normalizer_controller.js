import { Controller } from "@hotwired/stimulus"

// Normalizes lab XRF + LOI oxide reports to 100% (raw and ignited anhydrous),
// computes an approximate Seger UMF, and exports Glazy CSV or the GlazeCalc v1
// account-import envelope (`glazecalc-export` v1).
export default class extends Controller {
  static targets = [
    "materialName",
    "oxideInput",
    "closureBadge",
    "normalizedTbody",
    "umfReadout",
    "copyFeedback"
  ]

  static values = {
    molarWeights: Object,
    oxideGroups: Object
  }

  static OXIDE_ORDER = ["SiO2", "Al2O3", "Fe2O3", "CaO", "MgO", "Na2O", "K2O", "TiO2", "P2O5", "MnO", "LOI"]
  static FIRED_OXIDES = ["SiO2", "Al2O3", "Fe2O3", "CaO", "MgO", "Na2O", "K2O", "TiO2", "P2O5", "MnO"]

  connect() {
    this.recalculate()
  }

  disconnect() {
    if (this.feedbackTimer) {
      clearTimeout(this.feedbackTimer)
      this.feedbackTimer = null
    }
  }

  loadExample() {
    const sample = {
      SiO2: "61.4",
      Al2O3: "17.8",
      Fe2O3: "5.9",
      CaO: "2.1",
      MgO: "1.4",
      Na2O: "1.6",
      K2O: "2.9",
      TiO2: "0.8",
      P2O5: "0.2",
      MnO: "0.1",
      LOI: "5.4"
    }
    if (this.hasMaterialNameTarget) {
      this.materialNameTarget.value = "Example Creek Stoneware Clay"
    }
    this.oxideInputTargets.forEach((input) => {
      const ox = input.dataset.oxide
      input.value = sample[ox] || ""
    })
    this.recalculate()
  }

  recalculate() {
    const raw = {}
    this.oxideInputTargets.forEach((input) => {
      const ox = input.dataset.oxide
      const val = parseFloat(input.value)
      raw[ox] = Number.isFinite(val) && val > 0 ? val : 0
    })

    const rawSum = this.constructor.OXIDE_ORDER.reduce((sum, ox) => sum + (raw[ox] || 0), 0)
    const firedSum = this.constructor.FIRED_OXIDES.reduce((sum, ox) => sum + (raw[ox] || 0), 0)

    this.updateClosureBadge(rawSum)

    if (rawSum <= 0 || firedSum <= 0) {
      if (this.hasNormalizedTbodyTarget) this.normalizedTbodyTarget.innerHTML = ""
      if (this.hasUmfReadoutTarget) {
        this.umfReadoutTarget.textContent = "Enter your lab oxide weight percentages (+ LOI) above."
      }
      this.latestMaterial = null
      this.latestNormRaw = null
      return
    }

    const normRaw = this.normalizeHundredths(raw)
    const normIgnited = {}
    this.constructor.FIRED_OXIDES.forEach((ox) => {
      normIgnited[ox] = ((raw[ox] || 0) / firedSum) * 100
    })

    if (this.hasNormalizedTbodyTarget) {
      this.normalizedTbodyTarget.innerHTML = this.constructor.OXIDE_ORDER.map((ox) => {
        const rawVal = raw[ox] || 0
        const nRaw = normRaw[ox] || 0
        const nIgn = ox === "LOI" ? null : normIgnited[ox]
        return `
          <tr class="border-b border-[#E8DFD0] text-xs">
            <td class="py-1.5 pr-3 font-mono font-bold text-stone-900">${ox}</td>
            <td class="py-1.5 pr-3 font-mono tabular-nums text-stone-600">${rawVal.toFixed(2)}%</td>
            <td class="py-1.5 pr-3 font-mono tabular-nums font-semibold text-stone-900">${nRaw.toFixed(2)}%</td>
            <td class="py-1.5 font-mono tabular-nums text-[#1E4E79]">${nIgn === null ? "— (ignited off)" : `${nIgn.toFixed(2)}%`}</td>
          </tr>
        `
      }).join("")
    }

    const glazyUmf = this.buildGlazecalcMaterial(normRaw)
    if (this.hasUmfReadoutTarget) {
      this.umfReadoutTarget.textContent = glazyUmf.summary
    }

    this.latestNormRaw = normRaw
    this.latestMaterial = glazyUmf.material
  }

  // Rounds raw + LOI to exact 100.00% at 2 decimal places (clamping LOI <= 99.90)
  // matching Exporters::GlazecalcMaterialSerializer.
  normalizeHundredths(raw) {
    const total = this.constructor.OXIDE_ORDER.reduce((sum, ox) => sum + (raw[ox] || 0), 0)
    const scale = 100.0 / total
    const scaled = {}
    const hundredths = {}

    this.constructor.OXIDE_ORDER.forEach((ox) => {
      scaled[ox] = (raw[ox] || 0) * scale
      hundredths[ox] = Math.round(scaled[ox] * 100)
    })

    if (hundredths.LOI > 9990) {
      hundredths.LOI = 9990
    }

    const largestFired = this.constructor.FIRED_OXIDES.reduce((best, ox) =>
      scaled[ox] > scaled[best] ? ox : best
    , this.constructor.FIRED_OXIDES[0])

    const sumH = this.constructor.OXIDE_ORDER.reduce((sum, ox) => sum + hundredths[ox], 0)
    const residual = 10000 - sumH

    if (residual !== 0) {
      if (hundredths[largestFired] + residual >= 10) {
        hundredths[largestFired] += residual
      } else {
        let remaining = Math.abs(residual)
        const step = residual > 0 ? 1 : -1
        const ordered = [...this.constructor.FIRED_OXIDES].sort((a, b) => hundredths[b] - hundredths[a])
        ordered.forEach((ox) => {
          if (remaining === 0) return
          if (step > 0) {
            hundredths[ox] += remaining
            remaining = 0
          } else if (hundredths[ox] > 1) {
            const deduct = Math.min(remaining, hundredths[ox] - 1)
            hundredths[ox] -= deduct
            remaining -= deduct
          }
        })
      }
    }

    const out = {}
    this.constructor.OXIDE_ORDER.forEach((ox) => {
      out[ox] = Number((hundredths[ox] / 100.0).toFixed(2))
    })
    return out
  }

  buildGlazecalcMaterial(normRaw) {
    const mw = this.molarWeightsValue || {}
    const groups = this.oxideGroupsValue || {}
    const loi = normRaw.LOI || 0
    const molesPerGram = {}
    let fluxPerGram = 0

    this.constructor.FIRED_OXIDES.forEach((ox) => {
      const weight = mw[ox]
      const pct = normRaw[ox] || 0
      if (!weight || pct <= 0) {
        molesPerGram[ox] = 0
        return
      }
      const m = (pct / 100.0) / weight
      molesPerGram[ox] = m
      const grp = groups[ox]
      if (grp === "RO" || grp === "R2O") {
        fluxPerGram += m
      }
    })

    const rawEquivalent = fluxPerGram > 0 ? 1.0 / fluxPerGram : 100.0
    const equivalent = Number(rawEquivalent.toFixed(2))
    const formulaweight = Number((equivalent * (1.0 - loi / 100.0)).toFixed(2))

    const fields = []
    const analysis = {}
    const umf = {}
    const rawParts = []

    this.constructor.FIRED_OXIDES.forEach((ox) => {
      const pct = normRaw[ox] || 0
      if (pct <= 0) return

      const amountUnity = Number((molesPerGram[ox] * rawEquivalent).toFixed(4))
      fields.push({
        name: ox,
        amount: pct.toFixed(2),
        amountUnity
      })
      analysis[ox] = pct
      umf[ox] = amountUnity
      rawParts.push(`${ox} ${pct.toFixed(2)}%`)
    })

    if (loi > 0) {
      rawParts.push(`LOI ${loi.toFixed(2)}%`)
    }

    const name = (this.materialNameTarget?.value || "").trim() || "Wild Material Assay"
    const material = {
      name,
      fields,
      percentmole: "percent",
      loi,
      molecularweight: 100.0,
      equivalent,
      formulaweight,
      rawformula: rawParts.join(", "),
      analysis,
      oxideAnalysis: analysis,
      oxides: normRaw,
      umf: fluxPerGram > 0 ? umf : null,
      source: {
        kind: "lab_xrf",
        application: "detective-ceramic-ingredient-tailor",
        generated_at: new Date().toISOString()
      }
    }

    let summary
    if (fluxPerGram <= 0) {
      summary = "Fluxes (CaO/MgO/K₂O/Na₂O) = 0 — cannot compute RO/R₂O = 1.0 UMF (pure silica/kaolin)."
    } else {
      const sio2 = umf.SiO2 || 0
      const al2o3 = umf.Al2O3 || 0
      const fe2o3 = umf.Fe2O3 || 0
      const ratio = al2o3 > 0 ? (sio2 / al2o3).toFixed(2) : "—"
      summary = `Approx. UMF (RO/R₂O = 1.00): SiO₂ ${sio2.toFixed(2)} · Al₂O₃ ${al2o3.toFixed(2)} · Fe₂O₃ ${fe2o3.toFixed(2)} · Si:Al ${ratio} · Eq.Wt ${equivalent.toFixed(1)}`
    }

    return { material, summary }
  }

  buildGlazecalcEnvelope() {
    if (!this.latestMaterial) return null

    return {
      format: "glazecalc-export",
      version: 1,
      exportedAt: new Date().toISOString(),
      records: {
        materials: [this.latestMaterial]
      }
    }
  }

  updateClosureBadge(rawSum) {
    if (!this.hasClosureBadgeTarget) return

    if (rawSum <= 0) {
      this.closureBadgeTarget.textContent = "Raw total: 0.00%"
      this.closureBadgeTarget.className = "font-mono text-xs px-2.5 py-1 rounded-lg bg-stone-100 text-stone-700 border border-stone-300"
      return
    }

    if (rawSum >= 98.0 && rawSum <= 101.5) {
      this.closureBadgeTarget.textContent = `Raw closure: ${rawSum.toFixed(2)}% (Lab QA/QC OK)`
      this.closureBadgeTarget.className = "font-mono text-xs font-semibold px-2.5 py-1 rounded-lg bg-emerald-50 text-emerald-900 border border-emerald-300"
    } else if (rawSum >= 97.5 && rawSum <= 101.8) {
      this.closureBadgeTarget.textContent = `Raw closure: ${rawSum.toFixed(2)}% (Marginal)`
      this.closureBadgeTarget.className = "font-mono text-xs font-semibold px-2.5 py-1 rounded-lg bg-amber-50 text-amber-950 border border-amber-300"
    } else {
      this.closureBadgeTarget.textContent = `Raw closure: ${rawSum.toFixed(2)}% (Check missing LOI or 4-acid SiO₂ omission)`
      this.closureBadgeTarget.className = "font-mono text-xs font-semibold px-2.5 py-1 rounded-lg bg-red-50 text-red-900 border border-red-300"
    }
  }

  async copyGlazyCsv() {
    if (!this.latestNormRaw) return

    const keys = this.constructor.OXIDE_ORDER.filter((ox) => (this.latestNormRaw[ox] || 0) > 0)
    const csv = `${keys.join(",")}\n${keys.map((ox) => this.latestNormRaw[ox].toFixed(2)).join(",")}`
    await this.writeClipboard(csv, "Glazy oxide CSV copied to clipboard.")
  }

  async copyGlazeCalcJson() {
    const envelope = this.buildGlazecalcEnvelope()
    if (!envelope) return

    await this.writeClipboard(JSON.stringify(envelope, null, 2), "GlazeCalc import JSON copied to clipboard.")
  }

  downloadGlazeCalcJson() {
    const envelope = this.buildGlazecalcEnvelope()
    if (!envelope) return

    const slug = (this.latestMaterial.name || "wild-material")
      .toLowerCase()
      .replace(/[^a-z0-9]+/g, "-")
      .replace(/^-|-$/g, "") || "wild-material"
    const blob = new Blob([JSON.stringify(envelope, null, 2)], { type: "application/json" })
    const url = URL.createObjectURL(blob)
    const link = document.createElement("a")
    link.href = url
    link.download = `${slug}-glazecalc-import.json`
    document.body.appendChild(link)
    link.click()
    document.body.removeChild(link)
    URL.revokeObjectURL(url)
    this.showFeedback(`Downloaded ${slug}-glazecalc-import.json`, false)
  }

  async writeClipboard(text, successMessage) {
    try {
      if (navigator.clipboard && typeof navigator.clipboard.writeText === "function") {
        await navigator.clipboard.writeText(text)
        this.showFeedback(successMessage, false)
        return
      }

      const textarea = document.createElement("textarea")
      textarea.value = text
      textarea.setAttribute("readonly", "")
      textarea.style.position = "fixed"
      textarea.style.opacity = "0"
      document.body.appendChild(textarea)
      textarea.select()
      const ok = document.execCommand("copy")
      document.body.removeChild(textarea)

      if (ok) {
        this.showFeedback(successMessage, false)
      } else {
        this.showFeedback("Clipboard copy unavailable in this browser — use Download .json instead.", true)
      }
    } catch (_err) {
      this.showFeedback("Clipboard copy unavailable in this browser — use Download .json instead.", true)
    }
  }

  showFeedback(message, isError) {
    if (!this.hasCopyFeedbackTarget) return

    this.copyFeedbackTarget.textContent = message
    this.copyFeedbackTarget.classList.remove("hidden", "text-emerald-800", "text-red-700")
    this.copyFeedbackTarget.classList.add(isError ? "text-red-700" : "text-emerald-800")
    if (this.feedbackTimer) clearTimeout(this.feedbackTimer)
    this.feedbackTimer = setTimeout(() => {
      if (this.hasCopyFeedbackTarget) this.copyFeedbackTarget.classList.add("hidden")
    }, 3000)
  }
}
