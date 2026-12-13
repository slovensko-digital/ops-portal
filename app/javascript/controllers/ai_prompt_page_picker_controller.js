import { Controller } from "@hotwired/stimulus"

const PLACEHOLDER = "Bez odkazu, vyhľadajte stránku…"

// Picks the CMS page a check links to as More Info, in the check dialog of the checks view (ai-prompt-checks,
// which loads the check's link with load and is told of a pick by an ai-prompt-page-picker:change event). A search
// like the expected checks picker of a test case, for one page: the field shows the picked page, focused
// it is empty with the picked page as its placeholder and lists them all, typing filters them by title or path. The link is in a hidden field (value). A link
// the CMS has no page for stays in the list while the dialog is open, so saving keeps it.
//
// The list is a popover in the top layer above the modal, anchored to the field with CSS anchor
// positioning; where that is missing, place puts it under the field.
// Keyboard: arrows move in the list, Enter picks, Escape closes the list (not the modal) and leaves the
// picked page as it was.
export default class extends Controller {
  static targets = ["field", "value", "search", "options"]
  static values = { pages: Array }

  connect() {
    this.isOpen = false
    this.kept = null
    this.place = this.place.bind(this)
    // the modal's content scrolls, a scroll event does not bubble
    document.addEventListener("scroll", this.place, true)
    this.#showPicked()
  }

  disconnect() {
    document.removeEventListener("scroll", this.place, true)
  }

  // The link of the check the dialog opens with.
  load(link) {
    this.kept = link !== "" && !this.#page(link) ? link : null
    this.valueTarget.value = link
    this.#close()
  }

  open() {
    if (this.isOpen) return

    this.isOpen = true
    this.query = ""
    this.active = Math.max(this.#matching().findIndex(option => option.link === this.valueTarget.value), 0)
    this.searchTarget.placeholder = this.searchTarget.value || PLACEHOLDER
    this.searchTarget.value = ""
    this.#renderOptions()
  }

  filter() {
    this.isOpen = true
    this.query = this.searchTarget.value.trim()
    this.active = 0
    this.#renderOptions()
  }

  close() {
    this.#close()
  }

  // A click in the list keeps the focus in the search, so the list stays open.
  keepFocus(event) {
    event.preventDefault()
  }

  key(event) {
    const options = this.#matching()

    switch (event.key) {
      case "ArrowDown":
      case "ArrowUp":
        event.preventDefault()
        if (!this.isOpen) return this.open()

        this.active = Math.min(Math.max(this.active + (event.key === "ArrowDown" ? 1 : -1), 0), options.length - 1)
        this.#renderOptions()
        break
      case "Enter":
        event.preventDefault() // the check is saved with Uložiť, not by Enter in the search
        if (this.isOpen && options[this.active]) this.#pick(options[this.active].link)
        break
      case "Escape":
        if (this.isOpen) {
          event.preventDefault() // closes the list, the modal stays
          event.stopPropagation()
          this.#close()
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

  #pick(link) {
    const changed = link !== this.valueTarget.value
    this.valueTarget.value = link
    this.#close()
    if (changed) this.dispatch("change")
  }

  #close() {
    this.isOpen = false
    this.#renderOptions()
    this.#showPicked()
  }

  // No link, the link the CMS has no page for (kept), then the pages.
  #options() {
    return [
      { link: "", title: "bez odkazu" },
      ...(this.kept ? [{ link: this.kept, title: "stránka sa nenašla", missing: true }] : []),
      ...this.pagesValue.map(page => ({ link: page.path, title: page.title }))
    ]
  }

  #matching() {
    const query = normalize(this.query ?? "")
    return this.#options().filter(option => normalize(`${option.title} ${option.link}`).includes(query))
  }

  #page(link) {
    return this.pagesValue.find(page => page.path === link)
  }

  #showPicked() {
    const link = this.valueTarget.value
    const page = this.#page(link)
    this.searchTarget.value = link === "" ? "" : page ? `${page.title} (${link})` : `${link} (stránka sa nenašla)`
    this.searchTarget.placeholder = PLACEHOLDER
  }

  #renderOptions() {
    const list = this.optionsTarget
    if (this.isOpen && !list.matches(":popover-open")) list.showPopover()
    if (!this.isOpen && list.matches(":popover-open")) list.hidePopover()
    this.searchTarget.setAttribute("aria-expanded", this.isOpen)
    this.searchTarget.removeAttribute("aria-activedescendant")
    if (!this.isOpen) return

    const options = this.#matching()
    this.active = Math.min(this.active, options.length - 1)
    if (options.length === 0) {
      list.replaceChildren(element("li", `Stránka „${this.query}“ sa nenašla.`, "check-picker-empty"))
    } else {
      list.replaceChildren(...options.map((option, index) => this.#option(option, index)))
    }

    const active = list.querySelector(".active")
    if (active) {
      this.searchTarget.setAttribute("aria-activedescendant", active.id)
      active.scrollIntoView({ block: "nearest" })
    }
    this.place()
  }

  #option({ link, title, missing }, index) {
    const option = element("li", "", `check-picker-option${index === this.active ? " active" : ""}${missing ? " missing" : ""}`)
    option.id = `page_option_${index}`
    option.setAttribute("role", "option")
    option.setAttribute("aria-selected", link === this.valueTarget.value)
    option.append(element("span", title, "check-picker-title"))
    if (link !== "") option.append(element("span", link, "ai-prompt-page-picker-path"))
    option.addEventListener("click", () => this.#pick(link))
    return option
  }
}

function element(tag, text, className) {
  return Object.assign(document.createElement(tag), { textContent: text }, className ? { className } : {})
}

// "cist" finds "Podnet týkajúci sa čistenia potoka"
function normalize(text) {
  return text.normalize("NFD").replace(/\p{Diacritic}/gu, "").toLowerCase()
}
