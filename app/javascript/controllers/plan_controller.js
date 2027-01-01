import { Controller } from "@hotwired/stimulus"

// The same as Money::TYPED in app/models/money.rb: "1,234.50", "1.234,50", "1 234,5" or "1234".
const typed = /^([-−])?(\d+|[1-9]\d{0,2}([.,'’ ])\d{3}(?:\3\d{3})*)(?:(?!\3)[.,](\d{1,2}))?$/

// Gives whole øre or pence. Empty is nothing, and anything that isn't an amount is NaN.
const parse = (text, places) => {
  const clean = text.replace(/\s+/g, " ").trim()
  if (!clean) return 0

  const [, minus, whole, , part = ""] = clean.match(typed) || typedWithoutSeparator(clean)
  if (!whole || part.length > places) return NaN

  const amount = Number(whole.replace(/\D/g, "") + part.padEnd(places, "0"))
  return minus ? -amount : amount
}

// When there's no separator between the thousands, \3 is empty in JavaScript and the pattern above never lets a decimal
// point through.
const typedWithoutSeparator = (text) => {
  const [, minus, whole, part] = text.match(/^([-−])?(\d+)[.,](\d{1,2})$/) || []
  return [text, minus, whole, undefined, part]
}

// The same as Money#to_s.
const show = (minorUnits, { places, before, after }) => {
  if (Number.isNaN(minorUnits)) return "?"

  const digits = String(Math.abs(minorUnits)).padStart(Number(places) + 1, "0")
  const split = digits.length - Number(places)
  const whole = digits.slice(0, split).replace(/\B(?=(\d{3})+$)/g, ",")
  return `${minorUnits < 0 ? "-" : ""}${before}${whole}${Number(places) ? `.${digits.slice(split)}` : ""}${after}`
}

// Works out what's left in each account as the owner types, before anything is saved. Plan#left does the same sum.
export default class extends Controller {
  static targets = ["account", "line", "coming", "unsaved"]
  static values = { unsaved: Boolean }

  connect() {
    this.warn = (event) => {
      if (this.unsavedValue) event.preventDefault()
    }
    this.ask = (event) => {
      if (this.unsavedValue && !confirm("Leave without saving your plan?")) event.preventDefault()
    }
    addEventListener("beforeunload", this.warn)
    document.addEventListener("turbo:before-visit", this.ask)
    this.count()
  }

  disconnect() {
    removeEventListener("beforeunload", this.warn)
    document.removeEventListener("turbo:before-visit", this.ask)
  }

  change() {
    this.unsavedValue = true
    this.count()
  }

  // Every button in the plan saves everything. Another form, such as signing out, would lose what isn't saved, and by the
  // time the page changes it's too late to ask.
  send(event) {
    if (this.looking(event)) return

    const form = event.target
    const safe = form === this.element || form.dataset.deletesPlan || !this.unsavedValue
    if (!safe && !confirm("Leave without saving your plan?")) return event.detail.formSubmission.stop()

    this.unsavedBefore = this.unsavedValue
    this.unsavedValue = false
  }

  // Seeing what something would do doesn't save anything.
  looking(event) {
    return event.detail.formSubmission.submitter?.dataset.preview === "true"
  }

  // Such as when there's no connection.
  sent(event) {
    if (this.looking(event)) return
    if (!event.detail.success) this.unsavedValue ||= Boolean(this.unsavedBefore)
  }

  unsavedValueChanged(unsaved) {
    if (this.hasUnsavedTarget) this.unsavedTarget.hidden = !unsaved
  }

  // Turbo puts the page back as the server drew it, which is before the script had its say.
  redraw() {
    this.unsavedValueChanged(this.unsavedValue)
    this.count()
  }

  count() {
    const accounts = new Map(this.accountTargets.map((element) => [element.dataset.account, { element, left: Number(element.dataset.balance) }]))
    const arriving = new Map()
    const unexpected = []

    for (const line of this.lineTargets) {
      const field = (name) => line.querySelector(`[data-plan-target="${name}"]`)
      const from = accounts.get(line.dataset.account)
      const to = accounts.get(line.dataset.to)
      const times = Number(field("times")?.value || 1)
      const planned = parse(field("amount").value, from.element.dataset.places)
      if (to) arriving.set(line.id.replace("line_", ""), { times, planned: line.dataset.exchange === "true" ? parse(field("arriving").value, to.element.dataset.places) : planned })

      // Everyday spending that goes over comes off what was kept for the unexpected.
      const used = Number(line.dataset.used)
      if (line.dataset.kind === "category" && used > 0) from.over = (from.over || 0) + Math.max(used - planned, 0)
      if (line.dataset.kind === "unexpected") unexpected.push({ line, from, planned, used })
      else from.left -= this.stillNeeded(line, { planned, times, used })
    }
    for (const { line, from, planned, used } of unexpected) from.left -= this.stillNeeded(line, { planned, times: 1, used: used + (from.over || 0) })

    for (const line of this.comingTargets) {
      const { planned, times } = arriving.get(line.dataset.line)
      accounts.get(line.closest("[data-column]").dataset.column).left += this.stillNeeded(line, { planned, times, used: Number(line.dataset.used) })
      line.querySelector('[data-plan-target="arrives"]').textContent = show(planned * times, line.dataset)
    }

    for (const { element, left } of accounts.values()) {
      element.querySelector('[data-plan-target="left"]').textContent = show(left, element.dataset)
      element.classList.toggle("plan-left__account--short", left < 0)
    }
  }

  // What the plan still needs to keep for a line, or expects to arrive. PlanProgress::Done#still does the same.
  stillNeeded(line, { planned, times, used }) {
    const box = line.querySelector('[data-plan-target="paid"]')
    // One that can't be changed was ticked because of its payments, so they decide.
    const ticked = box && box.checked && !box.disabled
    const { way, seen } = line.dataset
    const rest = planned < 0 ? Math.min(Math.max(planned - used, planned), 0) : Math.max(Math.min(planned - used, planned), 0)

    let still = rest
    if (way === "each") still = planned * Math.max(times - Number(seen), 0)
    if (way === "whole" && used / planned >= Number(line.dataset.enough)) still = 0
    const words = line.querySelector('[data-plan-target="rest"]')
    if (words) words.textContent = used > planned && used > 0 ? `${show(used - planned, words.dataset)} over` : `${show(still, words.dataset)} left`
    line.classList.toggle("plan-line--paid", ticked || (way !== "pot" && Number(seen) > 0 && still === 0))
    return ticked ? 0 : still
  }
}
