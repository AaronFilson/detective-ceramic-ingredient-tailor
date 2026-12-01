import { Controller } from "@hotwired/stimulus"

// Updates the embedded Google Maps satellite preview when the user selects
// a published historical sample or mineral occurrence point.
export default class extends Controller {
  static targets = ["iframe", "externalLink", "activeLabel"]

  focusPoint(event) {
    const embedUrl = event.params.embedUrl
    const extUrl = event.params.extUrl
    const label = event.params.label

    if (embedUrl && this.hasIframeTarget) {
      this.iframeTarget.src = embedUrl
    }
    if (extUrl && this.hasExternalLinkTarget) {
      this.externalLinkTarget.href = extUrl
    }
    if (label && this.hasActiveLabelTarget) {
      this.activeLabelTarget.textContent = label
    }
    if (this.hasIframeTarget) {
      this.iframeTarget.scrollIntoView({ behavior: "smooth", block: "nearest" })
    }
  }
}
