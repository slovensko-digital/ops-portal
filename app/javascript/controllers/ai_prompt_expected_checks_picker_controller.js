import { Controller } from "@hotwired/stimulus"

// Picks the checks a generatechecks test case expects, in the test case form of the prompt playground: the
// picked checks as pills, then a search in the checks of the draft, which the checks view reads from the text
// (ai-prompt-checks, the outlet). Only a check of the draft can be picked, a new one is added in the checks view
// first. A picked check the draft does not have (renamed or removed since) is a red pill, a disabled one too: the
// test cannot pass with it. A disabled check can be picked, the list marks it.
//
// The list of checks is a popover: in the top layer above the test case modal, so the modal keeps its height,
// anchored to the field with CSS anchor positioning. Where that is missing, place puts it under the field.
// Keyboard: arrows move in the list, Enter picks, Escape closes the list (not the modal), Backspace in the
// empty search removes the last pill.
export default class extends Controller {
  static targets = ["field", "pills", "inputs", "search", "options", "hint", "pillTemplate"]
  static values = { selected: Array, name: String }
  static outlets = ["ai-prompt-checks"]

  connect() {
    this.selected = [...this.selectedValue]
    this.isOpen = false
    this.place = this.place.bind(this)
    // the modal's content scrolls, a scroll event does not bubble
    document.addEventListener("scroll", this.place, true)
    this.#render()
  }

  disconnect() {
    document.removeEventListener("scroll", this.place, true)
  }

  focusSearch(event) {
    if (event.target === event.currentTarget) this.searchTarget.focus()
  }

  open() {
    this.isOpen = true
    this.#renderOptions()
  }

  filter() {
    this.isOpen = true
    this.active = 0
    this.#renderOptions()
  }

  closeOnOutsideClick(event) {
    if (!this.element.contains(event.target)) this.#close()
  }

  key(event) {
    const titles = this.#matching()

    switch (event.key) {
      case "ArrowDown":
      case "ArrowUp":
        event.preventDefault()
        this.isOpen = true
        this.active = Math.min(Math.max((this.active ?? -1) + (event.key === "ArrowDown" ? 1 : -1), 0), titles.length - 1)
        this.#renderOptions()
        break
      case "Enter":
        event.preventDefault() // the form is saved with Uložiť, not by Enter in the search
        if (this.isOpen && titles[this.active ?? 0]) this.#toggle(titles[this.active ?? 0])
        break
      case "Escape":
        if (this.isOpen) {
          event.preventDefault() // closes the list, the modal stays
          event.stopPropagation()
          this.#close()
        }
        break
      case "Backspace":
        if (this.searchTarget.value === "" && this.selected.length > 0) {
          this.selected = this.selected.slice(0, -1)
          this.#render()
        }
        break
    }
  }

  // Only where the browser has no CSS anchor positioning: under the field, above it when it does not fit.
  place() {
    if (!this.optionsTarget.matches(":popover-open") || CSS.supports("anchor-name: --a")) return

    const field = this.fieldTarget.getBoundingClientRect()
    const list = this.optionsTarget
    const below = window.innerHeight - field.bottom
    Object.assign(list.style, { left: `${field.left}px`, width: `${field.width}px` })
    if (below < Math.min(list.scrollHeight, 240) + 8 && field.top > below) {
      Object.assign(list.style, { top: "auto", bottom: `${window.innerHeight - field.top + 2}px` })
    } else {
      Object.assign(list.style, { top: `${field.bottom + 2}px`, bottom: "auto" })
    }
  }

  #toggle(title) {
    this.selected = this.selected.includes(title) ? this.selected.filter(other => other !== title) : [...this.selected, title]
    // the search starts over after a pick, the list stays open for the next one
    this.searchTarget.value = ""
    this.active = null
    this.#render()
  }

  #close() {
    if (!this.isOpen) return

    this.isOpen = false
    this.#renderOptions()
  }

  // The checks of the draft, null when the checks view cannot read it.
  #checks() {
    return this.hasAiPromptChecksOutlet ? this.aiPromptChecksOutlet.checks : null
  }

  #matching() {
    const query = normalize(this.searchTarget.value.trim())
    return [...new Set((this.#checks() ?? []).map(check => check.title).filter(Boolean))].filter(title => normalize(title).includes(query))
  }

  #render() {
    const checks = this.#checks()
    const titles = checks?.map(check => check.title)
    const missing = titles ? this.selected.filter(title => !titles.includes(title)) : []
    const disabledTitles = (checks ?? []).filter(check => check.disabled).map(check => check.title)
    const disabled = this.selected.filter(title => disabledTitles.includes(title))

    this.pillsTarget.replaceChildren(...this.selected.map(title =>
      this.#pill(title, missing.includes(title) ? "missing" : disabled.includes(title) ? "disabled" : null)))
    this.inputsTarget.replaceChildren(...this.selected.map(title =>
      Object.assign(document.createElement("input"), { type: "hidden", name: this.nameValue, value: title })))
    this.searchTarget.placeholder = this.selected.length > 0 ? "Pridať ďalšiu…" : "Vyhľadajte kontrolu…"

    this.hintTarget.replaceChildren(...[
      this.selected.length === 0 && element("strong", "Žiadna: podnet prejde bez kontroly. "),
      missing.length > 0 && element("span", `${missing.map(quoted).join(", ")} v koncepte ${missing.length === 1 ? "nie je" : "nie sú"}. `, "missing-text"),
      disabled.length > 0 && element("span", `${disabled.map(quoted).join(", ")} ${disabled.length === 1 ? "je v koncepte vypnutá" : "sú v koncepte vypnuté"}, test neprejde. `, "missing-text"),
      checks ? "Len kontroly z konceptu." : "Koncept sa nedá prečítať."
    ].filter(Boolean))
    this.#renderOptions()
  }

  // problem: "missing" when the draft has no such check, "disabled" when it is disabled in it, else null
  #pill(title, problem) {
    const note = { missing: "nie je v koncepte", disabled: "vypnutá v koncepte" }[problem]
    const pill = this.pillTemplateTarget.content.firstElementChild.cloneNode(true)
    pill.querySelector("[data-pill-title]").textContent = title
    pill.querySelector(".check-pill-note").hidden = !note
    pill.querySelector(".check-pill-note").textContent = note ?? ""
    pill.classList.toggle("missing", Boolean(problem))
    pill.classList.toggle("disabled", problem === "disabled")
    pill.title = note ? `Kontrola ${problem === "missing" ? "nie je v koncepte" : "je v koncepte vypnutá"}, test neprejde. Kliknutím ju odoberiete.` : "Odobrať"
    pill.setAttribute("aria-label", `Odobrať ${title}${note ? ` (${note})` : ""}`)
    pill.addEventListener("click", (event) => {
      event.stopPropagation()
      this.#toggle(title)
      this.searchTarget.focus()
    })
    return pill
  }

  #renderOptions() {
    const list = this.optionsTarget
    if (this.isOpen && !list.matches(":popover-open")) list.showPopover()
    if (!this.isOpen && list.matches(":popover-open")) list.hidePopover()
    this.searchTarget.setAttribute("aria-expanded", this.isOpen)
    this.searchTarget.removeAttribute("aria-activedescendant")
    if (!this.isOpen) return

    const checks = this.#checks()
    const titles = this.#matching()
    const query = this.searchTarget.value.trim()
    if (this.active != null) this.active = Math.min(this.active, titles.length - 1)

    if (!checks) {
      list.replaceChildren(element("li", "Koncept sa nedá prečítať.", "check-picker-empty"))
    } else if (titles.length === 0) {
      list.replaceChildren(element("li", query ? `${quoted(query)} v koncepte nie je. Pridajte ju vľavo.` : "Koncept nemá kontroly.", "check-picker-empty"))
    } else {
      const byTitle = Object.fromEntries(checks.map(check => [check.title, check]))
      list.replaceChildren(...titles.map((title, index) => this.#option(title, byTitle[title], index)))
    }

    const active = list.querySelector(".active")
    if (active) {
      this.searchTarget.setAttribute("aria-activedescendant", active.id)
      active.scrollIntoView({ block: "nearest" })
    }
    this.place()
  }

  #option(title, { action, disabled }, index) {
    const picked = this.selected.includes(title)
    const option = element("li", "", `check-picker-option${index === this.active ? " active" : ""}`)
    option.id = `expected_option_${index}`
    option.setAttribute("role", "option")
    option.setAttribute("aria-selected", picked)
    option.append(
      element("span", picked ? "✓" : "", "check-box"),
      element("span", title, "check-picker-title"),
      element("span", "vypnutá", "badge check-disabled"),
      element("span", action ?? "", `badge check-action${action === "back" ? " back" : ""}`)
    )
    option.children[2].hidden = !disabled
    option.lastChild.hidden = !action
    option.firstChild.setAttribute("aria-hidden", "true")
    // mousedown, not click: the search keeps the focus
    option.addEventListener("mousedown", (event) => {
      event.preventDefault()
      this.active = index
      this.#toggle(title)
    })
    return option
  }
}

function element(tag, text, className) {
  return Object.assign(document.createElement(tag), { textContent: text }, className ? { className } : {})
}

function quoted(title) {
  return `„${title}“`
}

// "cist" finds "Čistenie potoka"
function normalize(text) {
  return text.normalize("NFD").replace(/\p{Diacritic}/gu, "").toLowerCase()
}
