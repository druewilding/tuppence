import { Controller } from "@hotwired/stimulus"

// Good news that goes away by itself, once there's been time to read it. It stays while the owner is pointing at it.
export default class extends Controller {
  connect() {
    this.start()
  }

  disconnect() {
    this.stay()
  }

  start() {
    this.stay()
    this.timer = setTimeout(() => this.dismiss(), 4000 + this.element.textContent.length * 50)
  }

  stay() {
    clearTimeout(this.timer)
  }

  // klods fades it out, unless the owner prefers less motion.
  dismiss() {
    this.stay()
    this.element.dataset.dismissing = ""
    if (getComputedStyle(this.element).animationName === "none") this.element.remove()
  }

  remove() {
    if ("dismissing" in this.element.dataset) this.element.remove()
  }
}
