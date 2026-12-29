import { Controller } from "@hotwired/stimulus"

// Copies some text, and says so on the button for a moment.
export default class extends Controller {
  static targets = ["text", "button"]

  connect() {
    this.label = this.buttonTarget.textContent
  }

  disconnect() {
    clearTimeout(this.timer)
    this.buttonTarget.textContent = this.label
  }

  async copy() {
    try {
      await navigator.clipboard.writeText(this.textTarget.textContent)
      this.say("Copied")
    } catch {
      getSelection().selectAllChildren(this.textTarget)
      this.say("Selected, now copy it")
    }
  }

  say(message) {
    this.buttonTarget.textContent = message
    clearTimeout(this.timer)
    this.timer = setTimeout(() => (this.buttonTarget.textContent = this.label), 2000)
  }
}
