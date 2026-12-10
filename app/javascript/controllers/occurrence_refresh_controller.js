import { Controller } from "@hotwired/stimulus"

// Submits mineral occurrence refresh via fetch without blocking Puma,
// polls /find/refresh_status, and reloads via Turbo when complete.
export default class extends Controller {
  static targets = ["button", "status"]
  static values = {
    statusUrlTemplate: String,
    token: String
  }

  connect() {
    if (this.tokenValue && this.statusUrlTemplateValue) {
      const url = `${this.statusUrlTemplateValue}?token=${encodeURIComponent(this.tokenValue)}`
      this.startPolling(url)
    }
  }

  disconnect() {
    if (this.pollTimer) {
      clearTimeout(this.pollTimer)
      this.pollTimer = null
    }
  }

  async submit(event) {
    event.preventDefault()
    const form = event.currentTarget
    const formData = new FormData(form)

    this.setBusy(true, "Querying public mineral inventories…")

    try {
      const csrf = document.querySelector("meta[name='csrf-token']")?.content
      const resp = await fetch(form.action, {
        method: "POST",
        headers: {
          Accept: "application/json",
          ...(csrf ? { "X-CSRF-Token": csrf } : {})
        },
        body: formData
      })

      if (!resp.ok) {
        const errData = await resp.json().catch(() => ({}))
        throw new Error(errData.error || `HTTP ${resp.status}`)
      }

      const data = await resp.json()
      if (data.status_url) {
        this.startPolling(data.status_url)
      } else {
        this.reloadPage()
      }
    } catch (error) {
      this.setBusy(false, error.message || "Could not refresh mineral inventories right now.")
    }
  }

  startPolling(statusUrl, attempt = 0, unknownCount = 0) {
    if (attempt >= 25) {
      this.setBusy(false, "Lookup is still running in background — reload in a moment.")
      return
    }

    this.setBusy(true, "Fetching USGS MRDS / regional portals / OSM…")

    this.pollTimer = setTimeout(async () => {
      try {
        const resp = await fetch(statusUrl, { headers: { Accept: "application/json" } })
        if (!resp.ok) throw new Error(`HTTP ${resp.status}`)
        const data = await resp.json()

        if (data.status === "completed") {
          this.setBusy(false, `Loaded ${data.count ?? 0} record(s) — updating…`)
          this.reloadPage()
        } else if (data.status === "failed") {
          this.setBusy(false, data.error || "Live mineral inventory lookup failed.")
        } else if (data.status === "unknown") {
          const nextUnknown = unknownCount + 1
          if (nextUnknown >= 3) {
            this.setBusy(false, "Refresh status expired or unavailable — reload to check updated records.")
          } else {
            this.startPolling(statusUrl, attempt + 1, nextUnknown)
          }
        } else {
          this.startPolling(statusUrl, attempt + 1, 0)
        }
      } catch (_error) {
        this.startPolling(statusUrl, attempt + 1, unknownCount)
      }
    }, 1500)
  }

  reloadPage() {
    const cleanUrl = new URL(window.location.href)
    cleanUrl.searchParams.delete("refresh_token")
    if (window.Turbo && typeof window.Turbo.visit === "function") {
      window.Turbo.visit(cleanUrl.toString())
    } else {
      window.location.assign(cleanUrl.toString())
    }
  }

  setBusy(busy, message) {
    if (this.hasButtonTarget) {
      this.buttonTarget.disabled = busy
      this.buttonTarget.classList.toggle("opacity-60", busy)
    }
    if (this.hasStatusTarget) {
      this.statusTarget.textContent = message || ""
      this.statusTarget.classList.toggle("hidden", !message)
    }
  }
}
