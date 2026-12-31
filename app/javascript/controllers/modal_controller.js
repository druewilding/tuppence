import { Controller } from "@hotwired/stimulus"

// Shows a payment on top of the page it was clicked on. Without this, or in a new tab, the link opens a page as usual.
export default class extends Controller {
  static targets = ["frame"]

  // Turbo fetches a page as soon as the pointer rests on its link. That would be the whole page, whose own frame is empty.
  wait(event) {
    if (event.target.closest("[data-modal]")) event.preventDefault()
  }

  open(event) {
    if (!event.target.closest("[data-modal]")) return

    // Neither Turbo nor the browser follows the link.
    event.preventDefault()
    event.detail.originalEvent.preventDefault()
    this.changed = false
    this.frameTarget.src = event.detail.url
  }

  show() {
    if (!this.element.open) this.element.showModal()
  }

  // The answer was another page, such as signing in.
  leave(event) {
    event.preventDefault()
    window.Turbo.visit(event.detail.response.url)
  }

  // Tuppence couldn't be reached, so this opens it as a page, which says so. Something being saved stays, as it was typed.
  unreachable({ target, detail: { request } }) {
    if (target === this.frameTarget && request.isSafe) location.href = request.url
  }

  // Once it's saved, the page underneath shows itself again. If there's a problem, it's shown in here. Turbo's own `isHTML`
  // is true for both.
  sent({ detail: { success, fetchResponse } }) {
    if (success && fetchResponse.contentType?.startsWith("text/vnd.turbo-stream.html")) this.close()
  }

  change() {
    this.changed = true
  }

  // A tap beside it closes it, unless that would lose something that was typed.
  outside(event) {
    if (event.target === this.element && !this.changed) this.close()
  }

  close() {
    if (this.element.open) this.element.close()
  }

  empty() {
    this.changed = false
    this.frameTarget.removeAttribute("src")
    this.frameTarget.replaceChildren()
  }
}
