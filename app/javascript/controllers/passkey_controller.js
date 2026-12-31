import { Controller } from "@hotwired/stimulus"

const toBytes = (text) =>
  Uint8Array.from(atob(text.replaceAll("-", "+").replaceAll("_", "/")), (character) => character.charCodeAt(0))

const toText = (buffer) =>
  btoa(String.fromCharCode(...new Uint8Array(buffer)))
    .replaceAll("+", "-")
    .replaceAll("/", "_")
    .replaceAll("=", "")

const problems = {
  InvalidStateError: "This device already has a passkey for me.",
  NotAllowedError: "That was cancelled, or it took too long. Have another go.",
  SecurityError: "Passkeys only work at my own address. Check the one in your browser.",
}

// Makes or uses a passkey when its form is sent. It asks Tuppence for a challenge, has the device sign it, then sends
// the form with the answer. Tuppence does the checking: app/controllers/concerns/passkey_checks.rb.
export default class extends Controller {
  static targets = ["credential", "problem", "button"]
  static values = { action: String, options: String }

  async submit(event) {
    if (this.credentialTarget.value) return
    event.preventDefault()

    this.show("")
    this.buttonTarget.disabled = true
    try {
      this.credentialTarget.value = JSON.stringify(await this.ask(await this.fetchOptions()))
      this.buttonTarget.disabled = false
      this.element.requestSubmit()
    } catch (error) {
      this.show(problems[error.name] || error.message)
      this.buttonTarget.disabled = false
    }
  }

  async fetchOptions() {
    if (!window.PublicKeyCredential) throw new Error("This browser can't use passkeys here.")

    const response = await fetch(this.optionsValue, {
      method: "POST",
      body: new FormData(this.element),
      headers: {
        Accept: "application/json",
        "X-CSRF-Token": document.querySelector("meta[name=csrf-token]")?.content || "",
      },
    }).catch(() => {
      throw new Error("I can't get through. Check your connection, then have another go.")
    })
    const options = await response.json().catch(() => ({}))
    if (!response.ok || !options.challenge) {
      throw new Error(options.error || "Something went wrong. Reload the page and have another go.")
    }
    return options
  }

  async ask(options) {
    const publicKey = { ...options, challenge: toBytes(options.challenge) }
    if (this.actionValue === "create") {
      publicKey.user = { ...options.user, id: toBytes(options.user.id) }
      publicKey.excludeCredentials = (options.excludeCredentials || []).map((one) => ({ ...one, id: toBytes(one.id) }))
    }
    const passkey = await navigator.credentials[this.actionValue]({ publicKey })

    const response = {}
    for (const name of ["clientDataJSON", "attestationObject", "authenticatorData", "signature", "userHandle"]) {
      if (passkey.response[name]) response[name] = toText(passkey.response[name])
    }
    return { id: passkey.id, rawId: toText(passkey.rawId), type: passkey.type, response }
  }

  show(problem) {
    this.problemTarget.textContent = problem
    this.problemTarget.hidden = !problem
  }
}
