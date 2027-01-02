import { Controller } from "@hotwired/stimulus"

// An open dialog, one whose form is on its way, or the menu on a phone. Showing the page again would lose them, along with
// whatever was typed.
const IN_USE = "dialog[open], dialog turbo-frame[src], .klods-page[data-sidebar-open]"

// Shows the page again in a moment, while something is happening in the background. What the owner is doing comes first.
export default class extends Controller {
  connect() {
    document.addEventListener("click", this.giveWay, { capture: true })
    this.wait()
  }

  disconnect() {
    document.removeEventListener("click", this.giveWay, { capture: true })
    clearTimeout(this.timer)
  }

  // Also after a morph, which keeps this element, so that it doesn't connect again.
  wait() {
    clearTimeout(this.timer)
    this.timer = setTimeout(() => this.show(), 2000)
  }

  show() {
    const { navigator } = window.Turbo
    // The owner may be on their way to another page already.
    if (navigator.currentVisit || document.querySelector(IN_USE)) return this.wait()

    window.Turbo.visit(location.href, { action: "replace" })
    this.visit = navigator.currentVisit
  }

  // The click may open something, which the page would close again if it arrived after that. So it doesn't arrive.
  giveWay = () => {
    const { navigator } = window.Turbo
    if (!this.visit || navigator.currentVisit !== this.visit) return

    navigator.stop()
    // Turbo only takes its progress bar away when a page arrives.
    navigator.adapter.visitCompleted(this.visit)
    this.wait()
  }
}
