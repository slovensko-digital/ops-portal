import { Controller } from "@hotwired/stimulus"

// The checks a generatechecks test case expects, on its card in the prompt playground. The checks view of the
// prompt (prompt-checks, which has these as outlets) marks those its draft has no check for: renamed or removed
// since, the test cannot pass with them.
export default class extends Controller {
  static targets = ["check", "note"]
  static values = { titles: Array, name: String }

  // titles: the check titles of the draft, null when the checks view cannot read it, nothing is marked then
  mark(titles) {
    const missing = titles ? this.titlesValue.filter(title => !titles.includes(title)) : []

    for (const check of this.checkTargets) {
      const isMissing = missing.includes(check.dataset.title)
      check.classList.toggle("missing", isMissing)
      check.title = isMissing ? "Kontrola nie je v koncepte" : ""
    }
    this.noteTarget.hidden = missing.length === 0
    this.noteTarget.textContent = missing.length === 0 ? "" :
      `${missing.map(title => `„${title}“`).join(", ")} v koncepte ${missing.length === 1 ? "nie je" : "nie sú"}, test neprejde.`
  }
}
