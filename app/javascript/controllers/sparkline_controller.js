import { Controller } from "@hotwired/stimulus"

// Says what was there on the day that's nearest to the pointer, or to a finger, and marks it on the line.
export default class extends Controller {
  static targets = ["note", "mark"]
  // Each day as [across, down, words]. The first two are out of 100, as Sparkline worked them out.
  static values = { points: Array }

  show(event) {
    const box = this.element.getBoundingClientRect()
    const across = Math.min(Math.max((event.clientX - box.left) / box.width, 0), 1)
    const [x, y, words] = this.pointsValue[Math.round(across * (this.pointsValue.length - 1))]

    this.noteTarget.textContent = words
    this.noteTarget.hidden = this.markTarget.hidden = false
    this.markTarget.style.left = `${x}%`
    this.markTarget.style.top = `${y}%`
    // Above the line's highest point, and never past either side.
    const half = this.noteTarget.offsetWidth / 2
    this.noteTarget.style.left = `${Math.min(Math.max((x / 100) * box.width, half), box.width - half)}px`
  }

  hide() {
    this.noteTarget.hidden = this.markTarget.hidden = true
  }
}
