// Configure your import map in config/importmap.rb. Read more: https://github.com/rails/importmap-rails
import "@hotwired/turbo-rails"
import * as ActiveStorage from "@rails/activestorage"
import "controllers"

ActiveStorage.start()

if ("serviceWorker" in navigator) {
  window.addEventListener("load", () => {
    const swUrl = document.querySelector("meta[name='service-worker-url']")?.content
    if (swUrl) {
      navigator.serviceWorker.register(swUrl).catch(() => {})
    }
  })
}
