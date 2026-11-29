import { Controller } from "@hotwired/stimulus"

// Toggles the right-hand sample workbench between:
//   - "studio": Ceramic Seger UMF, Oxide Wt%, Exports & Synthetic Twin focused (petrology accordions collapsed)
//   - "petrology": Full Petrology & Research mode (expands A-CN-K, TAS, Normative Mineralogy, VFT, Provenance & Audit drawers)
export default class extends Controller {
  static values = {
    current: { type: String, default: "studio" },
    url: String
  }

  connect() {
    this.syncButtons(this.currentValue)
  }

  switch(event) {
    const mode = event.params.mode
    if (!mode || (mode !== "studio" && mode !== "petrology")) return

    this.currentValue = mode
    this.element.dataset.workbenchPersona = mode
    this.syncButtons(mode)

    const drawers = this.element.querySelectorAll("details[data-persona-drawer='petrology']")
    drawers.forEach((drawer) => {
      drawer.open = mode === "petrology"
    })

    this.persistMode(mode)
  }

  syncButtons(mode) {
    const buttons = this.element.querySelectorAll("[data-persona-button]")
    buttons.forEach((btn) => {
      const active = btn.dataset.personaButton === mode
      btn.setAttribute("aria-pressed", active ? "true" : "false")
      if (active) {
        btn.classList.add("bg-[#1F1B18]", "text-[#FAF7F2]", "shadow-xs")
        btn.classList.remove("text-stone-600", "hover:text-stone-900")
      } else {
        btn.classList.remove("bg-[#1F1B18]", "text-[#FAF7F2]", "shadow-xs")
        btn.classList.add("text-stone-600", "hover:text-stone-900")
      }
    })
  }

  persistMode(mode) {
    if (!this.urlValue) return

    const csrfMeta = document.querySelector("meta[name='csrf-token']")
    const headers = {
      "Content-Type": "application/json",
      "Accept": "application/json"
    }
    if (csrfMeta) headers["X-CSRF-Token"] = csrfMeta.content

    fetch(this.urlValue, {
      method: "PATCH",
      headers,
      body: JSON.stringify({ workbench_persona: mode }),
      credentials: "same-origin"
    }).catch(() => {})
  }
}
