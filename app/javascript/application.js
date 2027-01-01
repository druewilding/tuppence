import { Turbo } from "@hotwired/turbo-rails"
import "controllers"
import { copyText, toggleSidebar } from "klods-js"

// A button can't be pressed twice while it's saving, but it isn't really disabled, as the keyboard would lose its place.
Turbo.config.forms.submitter = "aria-disabled"

// klods' own buttons do this with onclick, which the security policy blocks.
document.addEventListener("click", (e) => {
  const more = e.target.closest("button.klods-bottom-nav__item")
  if (more) toggleSidebar(more)
  const copy = e.target.closest(".klods-copy-button")
  if (copy) copyText(copy)
})

// Has a page ready for when Tuppence can't be reached (public/service-worker.js). If it can't, everything else still works.
// The first page may be from before signing in, so this looks at every page. Doing it again makes no difference.
document.addEventListener("turbo:load", () => {
  const serviceWorker = document.querySelector("meta[name=service-worker]")?.content
  if (serviceWorker) navigator.serviceWorker?.register(serviceWorker).catch(console.warn)
})
