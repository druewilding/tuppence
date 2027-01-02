import { Controller } from "@hotwired/stimulus"

// Narrows a list as the owner types. Nothing they type leaves the page, so no names end up in the server's logs.
export default class extends Controller {
  static targets = ["box", "group", "item", "nothing"]

  connect() {
    this.boxTarget.hidden = false
    // The browser may have kept what was typed, such as after going back.
    this.find()
  }

  find() {
    const typed = this.boxTarget.value.trim()
    const pattern = this.pattern(typed)
    let found = 0
    this.itemTargets.forEach((item) => {
      const name = item.dataset.name
      const byName = pattern.test(this.plain(name))
      // The owner's own names for some of its payments, which can be typed with or without the bank's.
      const own = byName ? [] : JSON.parse(item.dataset.ownNames).filter((some) => pattern.test(this.plain(`${name} ${some}`)))
      const fits = byName || own.length > 0
      // Or they wouldn't know why it's there.
      const why = item.querySelector("[data-found]")
      why.hidden = own.length === 0
      why.textContent = own.length ? `You've called some of these ${this.list(own)}` : ""
      // The whole row, as klods puts the data on the link inside it.
      item.closest("li").hidden = !fits
      if (fits) found += 1
    })
    this.groupTargets.forEach((group) => {
      group.hidden = !group.querySelector("li:not([hidden]) > [data-find-target=item]")
      // Some of what fits may be folded away.
      const more = group.querySelector("details")
      if (!more) return
      if (typed) more.open = true
      else if (this.typedBefore) more.open = false
      more.classList.toggle("finding", Boolean(typed))
    })
    this.typedBefore = Boolean(typed)
    this.nothingTarget.textContent = found ? "" : `I can't find “${typed}” here.`
  }

  list(names) {
    return new Intl.ListFormat("en-GB", { type: "conjunction" }).format(names.map((name) => `“${name}”`))
  }

  // Banks often garble letters that aren't in English, so "føtex" can arrive as "FOETEX" or "F?TEX". Spelling does the
  // same on the server. A question mark that's typed stands for any letter, so names can be typed as they're shown.
  pattern(typed) {
    return new RegExp(
      this.plain(typed).replace(/aa|ae|oe|ue|[aou?]/g, (some) =>
        some === "?" ? "(?:ae|oe|aa|.)" : `(?:${some[0]}[ae]?|\\?)`
      )
    )
  }

  // Only small letters and numbers, and a question mark for any letter that the bank lost.
  plain(text) {
    return text
      .toLowerCase()
      .replace(/[øö]/g, "oe")
      .replace(/å/g, "aa")
      .replace(/[æä]/g, "ae")
      .replace(/ü/g, "ue")
      .normalize("NFD")
      .replace(/\uFFFD/g, "?")
      .replace(/[^\p{L}\p{N}?]/gu, "")
  }
}
