const CACHE_VERSION = "dci-tailor-v3";
const PRECACHE_URLS = [
  "/",
  "/dug-up",
  "/studio-tools",
  "/labs",
  "/vendor/leaflet/leaflet.css",
  "/vendor/leaflet/leaflet.js"
];
const OFFLINE_HTML_PATHS = new Set(["/", "/dug-up", "/studio-tools", "/labs"]);

self.addEventListener("install", (event) => {
  event.waitUntil(
    caches.open(CACHE_VERSION)
      .then((cache) => cache.addAll(PRECACHE_URLS))
      .then(() => self.skipWaiting())
      .catch(() => {})
  );
});

self.addEventListener("activate", (event) => {
  event.waitUntil(
    caches.keys().then((keys) =>
      Promise.all(
        keys
          .filter((key) => key !== CACHE_VERSION)
          .map((key) => caches.delete(key))
      )
    ).then(() => self.clients.claim())
  );
});

self.addEventListener("fetch", (event) => {
  const { request } = event;
  if (request.method !== "GET") return;

  const url = new URL(request.url);
  if (url.origin !== self.location.origin) return;

  // Never cache live AJAX overlay or refresh status endpoints
  if (url.pathname.startsWith("/safety-map/overlay_data") || url.pathname.startsWith("/find/refresh_status")) {
    return;
  }

  // Stale-while-revalidate for static assets & vendored Leaflet
  if (
    url.pathname.startsWith("/assets/") ||
    url.pathname.startsWith("/vendor/") ||
    url.pathname === "/icon.png" ||
    url.pathname === "/icon.svg"
  ) {
    event.respondWith(
      caches.open(CACHE_VERSION).then((cache) =>
        cache.match(request).then((cached) => {
          const networkFetch = fetch(request)
            .then((response) => {
              if (response.ok) cache.put(request, response.clone());
              return response;
            })
            .catch(() => cached);
          return cached || networkFetch;
        })
      )
    );
    return;
  }

  // Network-first with offline cache fallback strictly for static/field HTML pages
  // (skips /find HTML so stale POST CSRF tokens are never cached).
  const acceptsHtml = (request.headers.get("accept") || "").includes("text/html");
  if ((request.mode === "navigate" || acceptsHtml) && OFFLINE_HTML_PATHS.has(url.pathname)) {
    event.respondWith(
      fetch(request)
        .then((response) => {
          if (response.ok) {
            const copy = response.clone();
            caches.open(CACHE_VERSION).then((cache) => cache.put(request, copy));
          }
          return response;
        })
        .catch(() =>
          caches.match(request).then(
            (cached) => cached || caches.match(url.pathname) || caches.match("/dug-up") || caches.match("/")
          )
        )
    );
  }
});
