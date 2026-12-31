import { Controller } from "@hotwired/stimulus"

// What the proxy in front of Tuppence says when Tuppence isn't running. public/service-worker.js has them too.
const NOT_ANSWERING = [502, 503, 504]

// Says when something couldn't be sent. The page stays as it was, so nothing that was typed is lost. It can't be sure, as
// the connection may have gone after Tuppence got it but before the answer came back.
export default class extends Controller {
  static targets = ["message"]

  // Turbo would show the proxy's own page instead of the one with everything in it.
  hold(event) {
    if (event.target.matches?.("form") && this.lost(event.detail.fetchResponse)) event.preventDefault()
  }

  sent({ detail: { error, fetchResponse } }) {
    if (error || this.lost(fetchResponse)) this.show()
  }

  // Nothing can be on top of an open dialog, so then it goes inside, with what's shown there.
  show() {
    this.clear()
    const place = document.querySelector("dialog[open] turbo-frame") || this.element
    place.append(this.messageTarget.content.cloneNode(true))
  }

  clear() {
    document.querySelectorAll("[data-unsent]").forEach((message) => message.remove())
  }

  lost(response) {
    return NOT_ANSWERING.includes(response?.statusCode)
  }
}
