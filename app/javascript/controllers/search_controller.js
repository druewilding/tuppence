import { Controller } from "@hotwired/stimulus"

// Looks for what the owner is typing once they pause, and shows it instead of the page's month.
export default class extends Controller {
  static targets = ["box", "form"]

  // The page may be new while the box is still the same, after a payment was changed or on the way back from another page.
  connect() {
    if (this.boxTarget.value.trim()) this.look()
  }

  disconnect() {
    clearTimeout(this.timer)
  }

  type() {
    clearTimeout(this.timer)
    this.timer = setTimeout(() => this.look(), 300)
  }

  // An empty box is sent too, so that the answer to an earlier one can't arrive after it.
  look() {
    this.formTarget.requestSubmit()
  }

  // Choosing this page in the menu starts again.
  leave({ detail }) {
    if (new URL(detail.url, location.href).pathname === location.pathname) this.boxTarget.value = ""
  }
}
