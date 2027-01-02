import { Controller } from "@hotwired/stimulus"

// Shows the page again in a moment, while something is happening in the background. An open dialog would be lost, along with
// whatever was typed in it, so that comes first.
export default class extends Controller {
  connect() {
    this.wait()
  }

  disconnect() {
    clearTimeout(this.timer)
  }

  // Also after a morph, which keeps this element, so that it doesn't connect again.
  wait() {
    clearTimeout(this.timer)
    this.timer = setTimeout(() => this.show(), 2000)
  }

  show() {
    if (document.querySelector("dialog[open]")) return this.wait()

    window.Turbo.visit(location.href, { action: "replace" })
  }
}
