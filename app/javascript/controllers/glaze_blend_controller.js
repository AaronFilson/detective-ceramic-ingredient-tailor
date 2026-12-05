import { Controller } from "@hotwired/stimulus"

// Empirical Line Blend (5/6/11 steps) and Triaxial Blend (10/15 points) generator
// for wild clay, wood ash, and crushed rock without requiring UMF lab chemistry.
export default class extends Controller {
  static targets = [
    "lineTabBtn",
    "triTabBtn",
    "linePanel",
    "triPanel",
    "lineMatA",
    "lineMatB",
    "lineSteps",
    "lineBatchG",
    "lineNote",
    "lineHeaderA",
    "lineHeaderB",
    "lineTbody",
    "triCornerA",
    "triCornerB",
    "triCornerC",
    "triPoints",
    "triBatchG",
    "triNote",
    "triGrid",
    "triHeaderA",
    "triHeaderB",
    "triHeaderC",
    "triTbody"
  ]

  static values = {
    presets: Object
  }

  static STORAGE_KEY = "dci_tailor:blend_notes:v1"

  connect() {
    this.mode = "line"
    this.notes = this.loadNotes()
    this.renderLine()
    this.renderTriaxial()
    this.syncTabs()
  }

  switchMode(event) {
    const next = event.params.mode
    if (next === "line" || next === "triaxial") {
      this.mode = next
      this.syncTabs()
    }
  }

  syncTabs() {
    const active = "bg-[#1F1B18] text-white border-[#1F1B18]"
    const inactive = "bg-white text-stone-700 border-[#D6C7B2] hover:bg-stone-100"

    if (this.hasLineTabBtnTarget) {
      this.lineTabBtnTarget.className = `px-3.5 py-2 rounded-xl border text-xs font-bold cursor-pointer ${this.mode === "line" ? active : inactive}`
    }
    if (this.hasTriTabBtnTarget) {
      this.triTabBtnTarget.className = `px-3.5 py-2 rounded-xl border text-xs font-bold cursor-pointer ${this.mode === "triaxial" ? active : inactive}`
    }
    if (this.hasLinePanelTarget) {
      this.linePanelTarget.classList.toggle("hidden", this.mode !== "line")
    }
    if (this.hasTriPanelTarget) {
      this.triPanelTarget.classList.toggle("hidden", this.mode !== "triaxial")
    }
  }

  applyLinePreset(event) {
    const key = event.params.key
    const preset = (this.presetsValue?.line || []).find((p) => p.key === key)
    if (!preset) return

    this.mode = "line"
    this.syncTabs()
    if (this.hasLineMatATarget) this.lineMatATarget.value = preset.material_a
    if (this.hasLineMatBTarget) this.lineMatBTarget.value = preset.material_b
    if (this.hasLineStepsTarget) this.lineStepsTarget.value = String(preset.steps)
    if (this.hasLineBatchGTarget) this.lineBatchGTarget.value = String(preset.batch_g)
    if (this.hasLineNoteTarget) this.lineNoteTarget.textContent = preset.note
    this.renderLine()
  }

  applyTriPreset(event) {
    const key = event.params.key
    const preset = (this.presetsValue?.triaxial || []).find((p) => p.key === key)
    if (!preset) return

    this.mode = "triaxial"
    this.syncTabs()
    if (this.hasTriCornerATarget) this.triCornerATarget.value = preset.corner_a
    if (this.hasTriCornerBTarget) this.triCornerBTarget.value = preset.corner_b
    if (this.hasTriCornerCTarget) this.triCornerCTarget.value = preset.corner_c
    if (this.hasTriPointsTarget) this.triPointsTarget.value = String(preset.points)
    if (this.hasTriBatchGTarget) this.triBatchGTarget.value = String(preset.batch_g)
    if (this.hasTriNoteTarget) this.triNoteTarget.textContent = preset.note
    this.renderTriaxial()
  }

  renderLine() {
    if (!this.hasLineTbodyTarget) return

    const matA = (this.lineMatATarget?.value || "").trim() || "Material A"
    const matB = (this.lineMatBTarget?.value || "").trim() || "Material B"
    const steps = Math.max(2, parseInt(this.lineStepsTarget?.value || "6", 10))
    const batchG = Math.max(1, parseFloat(this.lineBatchGTarget?.value || "50") || 50)
    const fluxPattern = /ash|whiting|dolomite|frit|flux|limestone/i
    const fluxyA = fluxPattern.test(matA)
    const fluxyB = fluxPattern.test(matB)

    if (this.hasLineHeaderATarget) this.lineHeaderATarget.textContent = matA
    if (this.hasLineHeaderBTarget) this.lineHeaderBTarget.textContent = matB

    const rows = []
    for (let i = 0; i < steps; i++) {
      const pctB = (i * 100) / (steps - 1)
      const pctA = 100 - pctB
      const gA = (batchG * pctA) / 100
      const gB = (batchG * pctB) / 100
      const tileId = `L${i + 1}`
      const noteKey = `line:${matA}:${matB}:${tileId}`
      const savedNote = this.notes[noteKey] || ""
      const cookieRisk = (fluxyA && pctA >= 60) || (fluxyB && pctB >= 60)

      rows.push(`
        <tr class="border-b border-[#E8DFD0] text-xs">
          <td class="py-2 pr-3 font-mono font-bold text-stone-900">
            ${tileId}
            ${cookieRisk ? '<span class="ml-1 inline-block px-1.5 py-0.5 rounded bg-amber-100 text-amber-900 text-[10px] font-sans font-semibold">Catch Cookie!</span>' : ""}
          </td>
          <td class="py-2 pr-3 font-mono tabular-nums">${pctA.toFixed(0)}% <span class="text-stone-500">(${gA.toFixed(1)} g)</span></td>
          <td class="py-2 pr-3 font-mono tabular-nums">${pctB.toFixed(0)}% <span class="text-stone-500">(${gB.toFixed(1)} g)</span></td>
          <td class="py-2">
            <input
              type="text"
              value="${this.escapeHtml(savedNote)}"
              placeholder="Cone, surface, melt, crazing/run notes…"
              data-note-key="${this.escapeHtml(noteKey)}"
              data-action="input->glaze-blend#saveNote"
              class="w-full rounded-lg border border-[#D6C7B2] bg-white px-2.5 py-1 text-xs text-stone-900"
            >
          </td>
        </tr>
      `)
    }

    this.lineTbodyTarget.innerHTML = rows.join("")
  }

  renderTriaxial() {
    if (!this.hasTriTbodyTarget || !this.hasTriGridTarget) return

    const aName = (this.triCornerATarget?.value || "").trim() || "Corner A"
    const bName = (this.triCornerBTarget?.value || "").trim() || "Corner B"
    const cName = (this.triCornerCTarget?.value || "").trim() || "Corner C"
    const numPoints = parseInt(this.triPointsTarget?.value || "15", 10)
    const batchG = Math.max(1, parseFloat(this.triBatchGTarget?.value || "40") || 40)
    const divisions = numPoints === 10 ? 3 : 4 // 10-pt (33.3% step) vs 15-pt (25% step)
    const pctDecimals = divisions === 3 ? 1 : 0

    if (this.hasTriHeaderATarget) this.triHeaderATarget.textContent = aName
    if (this.hasTriHeaderBTarget) this.triHeaderBTarget.textContent = bName
    if (this.hasTriHeaderCTarget) this.triHeaderCTarget.textContent = cName

    const points = []
    const gridRows = []
    let idx = 1

    for (let row = 0; row <= divisions; row++) {
      const aUnits = divisions - row
      const rowTiles = []
      for (let col = 0; col <= row; col++) {
        const cUnits = col
        const bUnits = row - col
        const pctA = (aUnits * 100) / divisions
        const pctB = (bUnits * 100) / divisions
        const pctC = (cUnits * 100) / divisions
        const tile = {
          num: idx,
          pctA,
          pctB,
          pctC,
          gA: (batchG * pctA) / 100,
          gB: (batchG * pctB) / 100,
          gC: (batchG * pctC) / 100
        }
        points.push(tile)
        rowTiles.push(tile)
        idx += 1
      }
      gridRows.push(rowTiles)
    }

    this.triGridTarget.innerHTML = `
      <div class="text-[11px] font-semibold text-stone-700 mb-2">
        Top = 100% ${this.escapeHtml(aName)} · Bottom-Left = 100% ${this.escapeHtml(bName)} · Bottom-Right = 100% ${this.escapeHtml(cName)}
      </div>
      <div class="space-y-1.5 flex flex-col items-center">
        ${gridRows
          .map(
            (r) => `
          <div class="flex items-center justify-center gap-1.5">
            ${r
              .map(
                (t) => `
              <div class="w-16 sm:w-20 rounded-lg border border-[#D6C7B2] bg-[#FAF7F2] px-1.5 py-1 text-center">
                <div class="font-mono text-[11px] font-bold text-[#963B1D]">#${t.num}</div>
                <div class="font-mono text-[9px] text-stone-600">${t.pctA.toFixed(pctDecimals)}/${t.pctB.toFixed(pctDecimals)}/${t.pctC.toFixed(pctDecimals)}</div>
              </div>
            `
              )
              .join("")}
          </div>
        `
          )
          .join("")}
      </div>
    `

    this.triTbodyTarget.innerHTML = points
      .map((t) => {
        const noteKey = `tri:${aName}:${bName}:${cName}:${numPoints}:#${t.num}`
        const savedNote = this.notes[noteKey] || ""
        const highFlux = t.pctB >= 65 || t.pctC >= 65
        return `
          <tr class="border-b border-[#E8DFD0] text-xs">
            <td class="py-1.5 pr-3 font-mono font-bold text-stone-900">
              #${t.num}
              ${highFlux ? '<span class="ml-1 inline-block px-1 py-0.5 rounded bg-amber-100 text-amber-900 text-[9px] font-sans font-semibold">Cookie!</span>' : ""}
            </td>
            <td class="py-1.5 pr-3 font-mono tabular-nums">${t.pctA.toFixed(pctDecimals)}% <span class="text-stone-500">(${t.gA.toFixed(1)}g)</span></td>
            <td class="py-1.5 pr-3 font-mono tabular-nums">${t.pctB.toFixed(pctDecimals)}% <span class="text-stone-500">(${t.gB.toFixed(1)}g)</span></td>
            <td class="py-1.5 pr-3 font-mono tabular-nums">${t.pctC.toFixed(pctDecimals)}% <span class="text-stone-500">(${t.gC.toFixed(1)}g)</span></td>
            <td class="py-1.5">
              <input
                type="text"
                value="${this.escapeHtml(savedNote)}"
                placeholder="Fired result…"
                data-note-key="${this.escapeHtml(noteKey)}"
                data-action="input->glaze-blend#saveNote"
                class="w-full rounded-lg border border-[#D6C7B2] bg-white px-2 py-1 text-xs text-stone-900"
              >
            </td>
          </tr>
        `
      })
      .join("")
  }

  saveNote(event) {
    const key = event.currentTarget.dataset.noteKey
    if (!key) return
    this.notes[key] = event.currentTarget.value
    try {
      window.localStorage.setItem(this.constructor.STORAGE_KEY, JSON.stringify(this.notes))
    } catch (_err) {
      // ignore storage errors
    }
  }

  printSheet() {
    window.print()
  }

  loadNotes() {
    try {
      const raw = window.localStorage.getItem(this.constructor.STORAGE_KEY)
      const parsed = raw ? JSON.parse(raw) : {}
      return parsed && typeof parsed === "object" ? parsed : {}
    } catch (_err) {
      return {}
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
