import { Controller } from "@hotwired/stimulus"

// Shows the page again in a moment, while something is happening in the background.
export default class extends Controller {
  connect() {
    this.timer = setTimeout(() => window.Turbo.visit(location.href, { action: "replace" }), 2000)
  }

  disconnect() {
    clearTimeout(this.timer)
  }
}
