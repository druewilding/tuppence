// Shows a page of Tuppence's own when the server can't be reached. Those few files are all it keeps: never pages about
// someone's money, which browsers aren't to keep copies of.

// Changing this name is what makes browsers fetch the files again. test/integration/offline_test.rb says what it should be.
const KEPT = "offline-f8d9de0fb32c"
const PAGE = "/offline.html"
const FILES = [PAGE, "/nunito.woff2", "/icon.svg"]

// What the proxy in front of Tuppence says when Tuppence isn't running.
const NOT_ANSWERING = [502, 503, 504]

self.addEventListener("install", (event) => {
  // "reload" goes past the browser's own copies, which could be old.
  const files = FILES.map((file) => new Request(file, { cache: "reload" }))
  event.waitUntil(caches.open(KEPT).then((cache) => cache.addAll(files)))
  self.skipWaiting()
})

self.addEventListener("activate", (event) => {
  event.waitUntil(tidy())
})

self.addEventListener("fetch", (event) => {
  const { request } = event
  if (request.method !== "GET") return

  if (request.mode === "navigate") {
    event.respondWith(page(event))
  } else if (FILES.includes(new URL(request.url).pathname)) {
    event.respondWith(fetch(request).catch(() => caches.match(request.url)))
  } else if (request.headers.get("Accept")?.includes("text/html")) {
    event.respondWith(pageForTurbo(request))
  }
})

async function tidy() {
  const names = await caches.keys()
  await Promise.all(names.filter((name) => name !== KEPT).map((name) => caches.delete(name)))
  // Lets the browser ask for a page while this script is still starting.
  await self.registration.navigationPreload?.enable()
  await self.clients.claim()
}

async function page({ request, preloadResponse }) {
  try {
    const response = (await preloadResponse) || (await fetch(request))
    if (!NOT_ANSWERING.includes(response.status)) return response
  } catch {
    // There's no connection.
  }
  return caches.match(PAGE)
}

// When Turbo can't fetch a page, it has the browser open it instead, which ends up in page() above.
async function pageForTurbo(request) {
  const response = await fetch(request)
  return NOT_ANSWERING.includes(response.status) ? Response.error() : response
}
