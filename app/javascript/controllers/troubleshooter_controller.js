import { Controller } from "@hotwired/stimulus"

// Client-side category and keyword filter for wild-clay & wild-glaze diagnostic cards.
export default class extends Controller {
  static targets = ["card", "searchInput", "filterBtn", "countLabel"]

  connect() {
    this.activeCategory = "all"
    this.applyFilter()
  }

  selectCategory(event) {
    this.activeCategory = event.params.category || "all"
    this.syncButtons()
    this.applyFilter()
  }

  search() {
    this.applyFilter()
  }

  syncButtons() {
    this.filterBtnTargets.forEach((btn) => {
      const cat = btn.dataset.troubleshooterCategoryParam
      const active = cat === this.activeCategory
      btn.className = active
        ? "px-3 py-1.5 rounded-lg text-xs font-bold bg-[#B84A27] text-white border border-[#B84A27] cursor-pointer"
        : "px-3 py-1.5 rounded-lg text-xs font-semibold bg-white text-stone-700 border border-[#D6C7B2] hover:bg-stone-100 cursor-pointer"
    })
  }

  applyFilter() {
    const query = (this.hasSearchInputTarget ? this.searchInputTarget.value : "").trim().toLowerCase()
    let shown = 0

    this.cardTargets.forEach((card) => {
      const cat = card.dataset.category || ""
      const text = (card.textContent || "").toLowerCase()
      const catMatch = this.activeCategory === "all" || cat === this.activeCategory
      const queryMatch = !query || text.includes(query)
      const visible = catMatch && queryMatch
      card.classList.toggle("hidden", !visible)
      if (visible) shown += 1
    })

    if (this.hasCountLabelTarget) {
      this.countLabelTarget.textContent = `${shown} matching symptom${shown === 1 ? "" : "s"}`
    }
  }
}
