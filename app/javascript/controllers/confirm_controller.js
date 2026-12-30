import { Controller } from "@hotwired/stimulus"

// Asks before sending a form that's outside Turbo. Inside it, use data-turbo-confirm instead.
export default class extends Controller {
  static values = { question: String }

  ask(event) {
    if (!confirm(this.questionValue)) event.preventDefault()
  }
}
