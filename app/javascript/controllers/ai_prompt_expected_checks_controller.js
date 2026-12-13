import { Controller } from "@hotwired/stimulus"

// The checks a generatechecks test case expects, on its card in the prompt playground. The checks view of the
// prompt (ai-prompt-checks, which has these as outlets) marks those its draft has no check for (renamed or removed
// since) and those disabled in it: the test cannot pass with them.
export default class extends Controller {
  static targets = ["check", "note"]
  static values = { titles: Array, name: String }

  // titles: the check titles of the draft, null when the checks view cannot read it, nothing is marked then.
  // disabled: the titles of its disabled checks.
  mark(titles, disabled = []) {
    const missing = titles ? this.titlesValue.filter(title => !titles.includes(title)) : []
    const off = titles ? this.titlesValue.filter(title => titles.includes(title) && disabled.includes(title)) : []

    for (const check of this.checkTargets) {
      const isMissing = missing.includes(check.dataset.title)
      const isOff = off.includes(check.dataset.title)
      check.classList.toggle("missing", isMissing || isOff)
      check.classList.toggle("disabled", isOff)
      check.title = isMissing ? "Kontrola nie je v koncepte" : isOff ? "Kontrola je v koncepte vypnutá" : ""
    }
    const reasons = [
      missing.length > 0 && `${quotedList(missing)} v koncepte ${missing.length === 1 ? "nie je" : "nie sú"}`,
      off.length > 0 && `${quotedList(off)} ${off.length === 1 ? "je v koncepte vypnutá" : "sú v koncepte vypnuté"}`
    ].filter(Boolean)
    this.noteTarget.hidden = reasons.length === 0
    this.noteTarget.textContent = reasons.length === 0 ? "" : `${reasons.join(", ")}, test neprejde.`
  }
}

function quotedList(titles) {
  return titles.map(title => `„${title}“`).join(", ")
}
