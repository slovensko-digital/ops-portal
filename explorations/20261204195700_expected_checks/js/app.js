import { Application, Controller } from "./stimulus.js"
import { PUBLISHED, TEST_CASES } from "./data.js"
import { ICONS } from "./icons.js"

// One controller for every option page; the variant (body data) says which pieces it has:
//   current  today: checkboxes of the published version + "Ďalšie očakávané kontroly", expected as text
//   a        picker, red titles, publish warning, rename offered in the check dialog
//   b        … rename offered after the check is saved, above the checks
//   c        … no offer, a list of missing titles above the test cases with Nahradiť za / Odobrať
//   a2       a + the list of c
//   a3       a with shorter texts in the modals, the case count as a pill, the picker list as a popover
const FEATURES = {
  current: {},
  a: { picker: true, renameInDialog: true },
  b: { picker: true, renameAfterSave: true },
  c: { picker: true, banner: true },
  a2: { picker: true, renameInDialog: true, banner: true },
  a3: { picker: true, renameInDialog: true, compact: true }
}

const FIELDS = ["title", "info", "more_info", "action", "rules"]
const ACTIONS = ["back", "confirm"]
const HEADING = /^## Checks dictionary[ \t]*$/
const SEPARATOR = /^---[ \t]*$/
const DIFF_CONTEXT = 3

function h(tag, attributes = {}, ...children) {
  const element = document.createElement(tag)
  for (const [name, value] of Object.entries(attributes)) {
    if (value == null || value === false) continue
    if (name === "data") Object.assign(element.dataset, value)
    else if (name === "html") element.innerHTML = value
    else if (name.startsWith("on")) element.addEventListener(name.slice(2), value)
    else element.setAttribute(name, value === true ? "" : value)
  }
  element.append(...children.flat().filter(child => child != null && child !== false))
  return element
}

const icon = (name) => h("span", { class: "icon", html: ICONS[name] })
const normalize = (text) => text.normalize("NFD").replace(/\p{Diacritic}/gu, "").toLowerCase()
const quoted = (title) => `„${title}“`
const unique = (list) => [...new Set(list)]

// Slovak counts: 1 testovací prípad, 2–4 testovacie prípady, 5+ testovacích prípadov
function cases(n) {
  if (n === 1) return "1 testovací prípad"
  if (n >= 2 && n <= 4) return `${n} testovacie prípady`
  return `${n} testovacích prípadov`
}
const expects = (n) => (n >= 2 && n <= 4 ? "očakávajú" : "očakáva")
const inCases = (n) => (n === 1 ? "v 1 testovacom prípade" : `v ${n} testovacích prípadoch`)

class PlaygroundController extends Controller {
  static targets = [
    "flash", "saveState", "checksButton", "textButton", "text", "view", "parseError", "editor", "intro", "checkCount",
    "checkList", "problems", "renameOffer", "changed", "unchanged",
    "checkDialog", "checkDialogTitle", "renameTests", "renameTestsBox", "renameTestsLabel", "renameTestsCases",
    "publishDialog", "publishProblems", "publishWarning", "publishDiff", "discardDialog", "confirmDialog", "confirmMessage",
    "caseCount", "missingBanner", "cases", "testCaseDialog", "testCaseTitle", "testCaseForm", "checkTitles",
    "picker", "pills", "search", "options", "pickerHint"
  ]
  static values = { variant: String }

  connect() {
    this.features = FEATURES[this.variantValue]
    this.restart()
    this.outsideClick = (event) => { if (this.hasPickerTarget && !this.pickerTarget.contains(event.target)) this.#closePicker() }
    document.addEventListener("click", this.outsideClick)
    this.testCaseDialogTarget.addEventListener("close", () => this.#closePicker())
    // a3, browsers without CSS anchor positioning: the popover is placed under the field by hand
    this.place = () => this.#placeOptions()
    window.addEventListener("resize", this.place)
    document.addEventListener("scroll", this.place, true)
  }

  disconnect() {
    document.removeEventListener("click", this.outsideClick)
    window.removeEventListener("resize", this.place)
    document.removeEventListener("scroll", this.place, true)
  }

  restart() {
    this.published = PUBLISHED
    this.draft = PUBLISHED
    this.cases = structuredClone(TEST_CASES)
    this.renames = new Map() // old title → new title, renamed by this admin in the check dialog
    this.offers = [] // b: { from, to }
    this.savedAt = null
    this.flashTarget.hidden = true
    this.#render()
  }

  // --- scenarios: another admin changes the shared draft

  janaRenames() {
    this.#changeDraftAsJana(parsed => {
      const index = parsed.checks.findIndex(check => check.title === "Parkovanie")
      if (index === -1) return null
      return { ...parsed, checks: parsed.checks.with(index, { ...this.#plain(parsed.checks[index]), title: "Nesprávne parkovanie" }) }
    }, "Jana premenovala kontrolu „Parkovanie“ na „Nesprávne parkovanie“.")
  }

  janaRemoves() {
    this.#changeDraftAsJana(parsed => {
      const index = parsed.checks.findIndex(check => check.title === "Vulgarizmy")
      if (index === -1) return null
      return { ...parsed, checks: parsed.checks.toSpliced(index, 1) }
    }, "Jana odstránila kontrolu „Vulgarizmy“.")
  }

  breakText() {
    this.draft = this.draft.replace("## Checks dictionary", "## Kontroly")
    this.#flash("Koncept je teraz verzia z histórie bez nadpisu „## Checks dictionary“.")
    this.#render()
  }

  #changeDraftAsJana(change, message) {
    const parsed = parse(this.draft)
    const changed = parsed.error ? null : change(parsed)
    if (!changed) return this.#flash("V koncepte nie je čo zmeniť, začnite odznova.")

    this.draft = compose(changed)
    this.#flash(`${message} Koncept sa vám načítal.`)
    this.#render()
  }

  // --- the prompt

  showChecks() {
    this.view = "checks"
    this.#renderPrompt()
  }

  showText() {
    this.view = "text"
    this.#renderPrompt()
  }

  addCheck() {
    this.editedIndex = null
    this.#openCheckDialog("Nová kontrola", { action: "confirm" })
  }

  editCheck(event) {
    this.editedIndex = Number(event.currentTarget.closest("[data-index]").dataset.index)
    const check = parse(this.draft).checks[this.editedIndex]
    this.#openCheckDialog(`Upraviť kontrolu: ${check.title}`, check)
  }

  checkTitleChanged() {
    if (!this.features.renameInDialog) return

    const from = this.editedTitle
    const to = this.#checkForm().elements.title.value.trim()
    const using = from ? this.#casesExpecting(from) : []
    const show = using.length > 0 && to !== "" && to !== from
    this.renameTestsTarget.hidden = !show
    if (!show) return

    this.renameTestsLabelTarget.textContent = this.features.compact
      ? `Premenovať aj ${inCases(using.length)}`
      : `Premenovať aj ${inCases(using.length)}, ktoré očakávajú ${quoted(from)}`
    const names = using.map(testCase => testCase.name).join(" · ")
    // a3: the names only on hover, the offer stays one line
    this.renameTestsCasesTarget.textContent = this.features.compact ? "" : names
    this.renameTestsLabelTarget.title = this.features.compact ? names : ""
  }

  saveCheck(event) {
    event.preventDefault()
    const form = this.#checkForm()
    const check = Object.fromEntries(FIELDS.map(field => [field, form.elements[field].value]))
    check.title = check.title.trim()
    const parsed = parse(this.draft)
    const from = this.editedTitle
    this.checkDialogTarget.close()

    this.draft = compose(this.editedIndex == null
      ? { ...parsed, checks: [...parsed.checks, check] }
      : { ...parsed, checks: parsed.checks.with(this.editedIndex, check) })
    this.savedAt = new Date()

    const using = from && from !== check.title ? this.#casesExpecting(from) : []
    if (using.length > 0) {
      this.renames.set(from, check.title)
      if (this.features.renameInDialog && this.renameTestsBoxTarget.checked) {
        this.#renameInCases(from, check.title)
      } else if (this.features.renameAfterSave) {
        this.offers = [...this.offers.filter(offer => offer.from !== from), { from, to: check.title }]
      }
    }
    this.#render()
  }

  removeCheck(event) {
    const index = Number(event.currentTarget.closest("[data-index]").dataset.index)
    const title = parse(this.draft).checks[index].title
    const using = this.features.picker ? this.#casesExpecting(title) : []

    this.#confirm([
      h("p", {}, `Naozaj odstrániť kontrolu ${title || "bez názvu"}?`),
      using.length > 0 && (this.features.compact
        ? h("p", {}, `Očakáva${using.length >= 2 && using.length <= 4 ? "jú" : ""} ju ${cases(using.length)}, ostane v nich červená.`)
        : h("p", {}, `${cases(using.length)} ju ${expects(using.length)}: ${using.map(testCase => testCase.name).join(", ")}. `,
          "Kontrola v nich ostane označená červenou, kým ju neodoberiete alebo nevrátite do konceptu."))
    ], "Odstrániť", () => {
      const parsed = parse(this.draft)
      this.draft = compose({ ...parsed, checks: parsed.checks.toSpliced(index, 1) })
      this.savedAt = new Date()
      this.#render()
    })
  }

  acceptOffer(event) {
    const offer = this.offers[Number(event.currentTarget.dataset.offer)]
    this.#renameInCases(offer.from, offer.to)
    this.offers = this.offers.filter(other => other !== offer)
    this.#render()
  }

  dismissOffer(event) {
    this.offers = this.offers.toSpliced(Number(event.currentTarget.dataset.offer), 1)
    this.#render()
  }

  openDiscard() {
    this.discardDialogTarget.showModal()
  }

  discard() {
    this.draft = this.published
    this.discardDialogTarget.close()
    this.#flash("Koncept je vrátený na publikovanú verziu.")
    this.#render()
  }

  openPublish() {
    const parsed = parse(this.draft)
    const problems = this.#problems(parsed)
    this.publishProblemsTarget.replaceChildren(...problems.map(problem => h("li", {}, problem)))
    this.publishProblemsTarget.hidden = problems.length === 0

    if (this.hasPublishWarningTarget) {
      const missing = this.#missing()
      this.publishWarningTarget.hidden = missing.size === 0
      this.publishWarningTarget.replaceChildren(...[
        h("p", {}, "Testovacie prípady očakávajú kontroly, ktoré v koncepte nie sú. Publikovať sa dá, ale tieto testy neprejdú:"),
        h("ul", {}, [...missing].map(([title, using]) => h("li", {}, h("strong", {}, quoted(title)), `: ${using.map(testCase => testCase.name).join(", ")}`))),
        this.features.banner && h("p", { class: "hint" }, "Opraviť ich môžete nad testovacími prípadmi.")
      ].filter(Boolean))
    }

    renderDiff(this.publishDiffTarget, this.published, this.draft, "Koncept je rovnaký ako publikovaná verzia.")
    this.publishDialogTarget.showModal()
  }

  publish() {
    this.published = this.draft
    this.publishDialogTarget.close()
    this.#flash("Koncept je publikovaný.")
    this.#render()
  }

  confirmed() {
    this.confirmDialogTarget.close()
    this.onConfirm?.()
  }

  // --- test cases

  newTestCase() {
    this.#openTestCase(null)
  }

  editTestCase(event) {
    this.#openTestCase(this.cases.find(testCase => testCase.id === Number(event.currentTarget.dataset.id)))
  }

  saveTestCase(event) {
    event.preventDefault()
    const form = this.testCaseFormTarget
    const value = (name) => form.elements[`ai_prompt_test_case[${name}]`].value.trim()
    let expected
    if (this.features.picker) {
      expected = [...this.selected]
    } else {
      expected = unique([
        ...[...form.querySelectorAll("input[name='ai_prompt_test_case[expected][]']:checked")].map(box => box.value),
        ...value("extra_expected").split("\n").map(line => line.trim()).filter(Boolean)
      ])
    }

    const attributes = { name: value("name"), title: value("title"), description: value("description"), address: value("address"), expected }
    if (this.editingCase) Object.assign(this.editingCase, attributes)
    else this.cases.push({ id: Math.max(0, ...this.cases.map(testCase => testCase.id)) + 1, ...attributes })

    this.testCaseDialogTarget.close()
    this.#flash(`Uložené. Formulár by poslal ai_prompt_test_case[expected][] = ${JSON.stringify(expected)}`)
    this.#render()
  }

  // b, c: replace a missing title in the cases with a check of the draft
  replaceMissing(event) {
    const from = event.currentTarget.dataset.title
    const to = event.currentTarget.closest("li").querySelector("select").value
    if (!to) return this.#flash("Vyberte kontrolu, za ktorú ju nahradiť.")

    this.#renameInCases(from, to)
    this.#render()
  }

  removeMissing(event) {
    const title = event.currentTarget.dataset.title
    const using = this.#casesExpecting(title)
    const emptied = using.filter(testCase => testCase.expected.length === 1)

    this.#confirm([
      h("p", {}, `Odobrať ${quoted(title)} z očakávaných kontrol ${using.length === 1 ? "prípadu" : "prípadov"} ${using.map(testCase => testCase.name).join(", ")}?`),
      emptied.length > 0 && h("p", {}, `${cases(emptied.length)} potom ${expects(emptied.length)}, že podnet prejde bez kontroly.`)
    ], "Odobrať", () => {
      for (const testCase of using) testCase.expected = testCase.expected.filter(expected => expected !== title)
      this.#flash(`${quoted(title)} je odobratá ${inCases(using.length)}.`)
      this.#render()
    })
  }

  // --- the picker of expected checks

  focusPicker(event) {
    if (event.target === event.currentTarget) this.searchTarget.focus()
  }

  openPicker() {
    this.pickerOpen = true
    this.#renderOptions()
  }

  filterPicker() {
    this.pickerOpen = true
    this.active = 0
    this.#renderOptions()
  }

  pickerKey(event) {
    const options = this.#visibleOptions()
    switch (event.key) {
      case "ArrowDown":
      case "ArrowUp":
        event.preventDefault()
        this.pickerOpen = true
        this.active = Math.min(Math.max((this.active ?? -1) + (event.key === "ArrowDown" ? 1 : -1), 0), options.length - 1)
        this.#renderOptions()
        break
      case "Enter":
        event.preventDefault() // the form is saved with Uložiť, not by Enter in the search
        if (this.pickerOpen && options[this.active ?? 0]) this.#toggle(options[this.active ?? 0])
        break
      case "Escape":
        if (this.pickerOpen) {
          event.preventDefault() // closes the list, not the modal
          event.stopPropagation()
          this.#closePicker()
        }
        break
      case "Backspace":
        if (this.searchTarget.value === "" && this.selected.length > 0) {
          this.selected = this.selected.slice(0, -1)
          this.#renderPicker()
        }
        break
    }
  }

  #toggle(title) {
    this.selected = this.selected.includes(title) ? this.selected.filter(other => other !== title) : [...this.selected, title]
    // the search starts over after a pick, the list stays open for the next one
    this.searchTarget.value = ""
    this.active = null
    this.#renderPicker()
  }

  #closePicker() {
    if (!this.pickerOpen) return
    this.pickerOpen = false
    this.#renderOptions()
  }

  // Only where CSS anchor positioning is missing (see proto.css): under the field, or above it when it does not fit.
  #placeOptions() {
    if (!this.hasOptionsTarget || !this.optionsTarget.matches?.(":popover-open") || CSS.supports("anchor-name: --a")) return

    const field = this.pickerTarget.querySelector(".check-picker-field").getBoundingClientRect()
    const list = this.optionsTarget
    const below = window.innerHeight - field.bottom
    Object.assign(list.style, { left: `${field.left}px`, width: `${field.width}px`, right: "auto" })
    if (below < Math.min(list.scrollHeight, 240) + 8 && field.top > below) {
      Object.assign(list.style, { top: "auto", bottom: `${window.innerHeight - field.top + 2}px` })
    } else {
      Object.assign(list.style, { top: `${field.bottom + 2}px`, bottom: "auto" })
    }
  }

  #visibleOptions() {
    const titles = this.#draftTitles() ?? []
    const query = normalize(this.searchTarget.value.trim())
    return titles.filter(title => normalize(title).includes(query))
  }

  #openTestCase(testCase) {
    this.editingCase = testCase
    this.testCaseTitleTarget.textContent = testCase ? `Upraviť: ${testCase.name}` : "Nový testovací prípad"
    const form = this.testCaseFormTarget
    form.reset()
    for (const name of ["name", "title", "description", "address"]) form.elements[`ai_prompt_test_case[${name}]`].value = testCase?.[name] ?? ""
    const expected = testCase?.expected ?? []

    if (this.features.picker) {
      this.selected = [...expected]
      this.searchTarget.value = ""
      this.pickerOpen = false
      this.#renderPicker()
    } else {
      // today: the titles of the published version, and those the case expects
      const titles = unique([...[...this.published.matchAll(/^Title:[ \t]*(.+?)[ \t]*$/gm)].map(match => match[1]), ...expected])
      this.checkTitlesTarget.replaceChildren(...titles.map(title => h("label", {},
        h("input", { type: "checkbox", name: "ai_prompt_test_case[expected][]", value: title, checked: expected.includes(title) }), title)))
    }
    this.testCaseDialogTarget.showModal()
  }

  #renderPicker() {
    const titles = this.#draftTitles()
    this.pillsTarget.replaceChildren(...this.selected.map(title => {
      const missing = titles != null && !titles.includes(title)
      return h("button", {
        type: "button", class: `check-pill${missing ? " missing" : ""}`,
        title: missing ? "Kontrola nie je v koncepte, test neprejde. Kliknutím ju odoberiete." : "Odobrať",
        "aria-label": `Odobrať ${title}${missing ? " (nie je v koncepte)" : ""}`,
        onclick: (event) => { event.stopPropagation(); this.#toggle(title); this.searchTarget.focus() }
      }, title, missing && h("span", { class: "check-pill-note" }, "nie je v koncepte"), icon("x"))
    }), ...this.selected.map(title => h("input", { type: "hidden", name: "ai_prompt_test_case[expected][]", value: title })))

    this.searchTarget.placeholder = this.selected.length > 0 ? "Pridať ďalšiu…" : "Vyhľadajte kontrolu…"

    const missing = titles == null ? [] : this.selected.filter(title => !titles.includes(title))
    if (this.features.compact) {
      this.pickerHintTarget.replaceChildren(...[
        this.selected.length === 0 && h("strong", {}, "Žiadna: podnet prejde bez kontroly. "),
        missing.length > 0 && h("span", { class: "missing-text" }, `${missing.map(quoted).join(", ")} v koncepte ${missing.length === 1 ? "nie je" : "nie sú"}. `),
        titles == null ? "Koncept sa nedá prečítať." : "Len kontroly z konceptu."
      ].filter(Boolean))
      return this.#renderOptions()
    }
    this.pickerHintTarget.replaceChildren(...[
      this.selected.length === 0 && h("strong", {}, "Žiadna kontrola: podnet má prejsť bez kontroly. "),
      missing.length > 0 && h("span", { class: "missing-text" }, `${missing.map(quoted).join(", ")} v koncepte ${missing.length === 1 ? "nie je" : "nie sú"}, test neprejde. `),
      titles == null
        ? "Kontroly sa z konceptu nedajú načítať, vyberať sa dajú až po jeho oprave."
        : "Test prejde, ak model vráti presne tieto kontroly. Vybrať sa dajú kontroly konceptu, novú pridajte najprv vľavo."
    ].filter(Boolean))
    this.#renderOptions()
  }

  #renderOptions() {
    const open = Boolean(this.pickerOpen)
    if (this.optionsTarget.hasAttribute("popover")) {
      if (open && !this.optionsTarget.matches(":popover-open")) this.optionsTarget.showPopover()
      if (!open && this.optionsTarget.matches(":popover-open")) this.optionsTarget.hidePopover()
    } else {
      this.optionsTarget.hidden = !open
    }
    this.searchTarget.setAttribute("aria-expanded", open)
    if (!open) return this.searchTarget.removeAttribute("aria-activedescendant")

    const titles = this.#draftTitles()
    const options = this.#visibleOptions()
    const query = this.searchTarget.value.trim()
    if (this.active != null && this.active >= options.length) this.active = options.length - 1
    const actions = Object.fromEntries((parse(this.draft).checks ?? []).map(check => [check.title, check.action]))

    if (titles == null) {
      this.optionsTarget.replaceChildren(h("li", { class: "check-picker-empty" }, "Kontroly sa z konceptu nedajú načítať."))
    } else if (options.length === 0) {
      this.optionsTarget.replaceChildren(h("li", { class: "check-picker-empty" }, this.features.compact
        ? `${quoted(query)} v koncepte nie je. Pridajte ju vľavo.`
        : `Kontrola ${quoted(query)} v koncepte nie je. Pridajte ju najprv v ľavom paneli (Pridať kontrolu).`))
    } else {
      this.optionsTarget.replaceChildren(...options.map((title, index) => h("li", {
        id: `expected_option_${index}`, role: "option", class: `check-picker-option${index === this.active ? " active" : ""}`,
        "aria-selected": this.selected.includes(title),
        onmousedown: (event) => { event.preventDefault(); this.active = index; this.#toggle(title) }
      }, h("span", { class: "check-box", "aria-hidden": "true" }, this.selected.includes(title) ? "✓" : ""),
         h("span", { class: "check-picker-title" }, title),
         h("span", { class: `badge check-action${actions[title] === "back" ? " back" : ""}` }, actions[title] ?? ""))))
    }
    this.#placeOptions()
    const active = this.optionsTarget.querySelector(".active")
    if (active) {
      this.searchTarget.setAttribute("aria-activedescendant", active.id)
      active.scrollIntoView({ block: "nearest" })
    } else {
      this.searchTarget.removeAttribute("aria-activedescendant")
    }
  }

  // --- rendering

  #render() {
    this.view ??= "checks"
    this.#renderPrompt()
    this.#renderCases()
    this.#renderBanner()
  }

  #renderPrompt() {
    const parsed = parse(this.draft)
    this.textTarget.value = this.draft
    this.textTarget.hidden = this.view !== "text"
    this.viewTarget.hidden = this.view !== "checks"
    this.textButtonTarget.setAttribute("aria-pressed", this.view === "text")
    this.checksButtonTarget.setAttribute("aria-pressed", this.view === "checks")

    this.parseErrorTarget.hidden = !parsed.error
    this.parseErrorTarget.textContent = parsed.error ?? ""
    this.editorTarget.hidden = Boolean(parsed.error)
    this.introTarget.value = parsed.error ? "" : parsed.intro.join("\n")

    this.checkCountTarget.textContent = parsed.checks.length
    this.checkListTarget.replaceChildren(...parsed.checks.map((check, index) => this.#checkItem(check, index)))

    const problems = this.#problems(parsed)
    this.problemsTarget.replaceChildren(...problems.map(problem => h("li", {}, problem)))
    this.problemsTarget.hidden = problems.length === 0 || Boolean(parsed.error)

    this.changedTarget.hidden = this.draft === this.published
    this.unchangedTarget.hidden = this.draft !== this.published
    this.saveStateTarget.textContent = this.savedAt ? `Uložené ${this.savedAt.toLocaleTimeString("sk", { hour: "2-digit", minute: "2-digit" })}` : ""

    if (this.hasRenameOfferTarget) this.#renderOffers()
    for (const box of [this.textTarget, this.introTarget]) {
      if (box.hidden || box.closest("[hidden]")) continue
      box.style.height = "auto"
      box.style.height = `${box.scrollHeight + 2}px`
    }
  }

  #checkItem(check, index) {
    const used = this.features.picker ? this.#casesExpecting(check.title).length : 0
    return h("li", { class: "check", data: { index } },
      h("div", { class: "check-header" },
        h("span", { class: "check-title" }, check.title),
        h("span", { class: `badge check-action${check.action === "back" ? " back" : ""}` }, check.action),
        used > 0 && h("span", { class: this.features.compact ? "usage-pill" : "hint check-usage", title: "Testovacie prípady, ktoré ju očakávajú" }, cases(used)),
        h("button", { type: "button", class: "icon-button push-right", title: "Upraviť", "aria-label": "Upraviť", onclick: (event) => this.editCheck(event) }, icon("pencil")),
        h("button", { type: "button", class: "icon-button danger", title: "Odstrániť", "aria-label": "Odstrániť", onclick: (event) => this.removeCheck(event) }, icon("trash-2"))),
      h("div", { class: "hint check-rules" }, rules(check.rules).join(" · ")))
  }

  #renderOffers() {
    // an offer is gone when no case expects the old title any more (renamed back, fixed elsewhere)
    this.offers = this.offers.filter(offer => this.#casesExpecting(offer.from).length > 0)
    const titles = this.#draftTitles() ?? []
    this.renameOfferTarget.hidden = this.offers.length === 0
    this.renameOfferTarget.replaceChildren(...this.offers.map((offer, index) => {
      const using = this.#casesExpecting(offer.from)
      return h("div", { class: "rename-offer-row" },
        h("p", {}, `Kontrolu ${quoted(offer.from)} ste premenovali na ${quoted(offer.to)}. `,
          `${cases(using.length)} ${expects(using.length)} pôvodný názov: ${using.map(testCase => testCase.name).join(", ")}.`),
        h("div", { class: "conflict-actions" },
          h("button", { type: "button", class: "primary", data: { offer: index }, disabled: !titles.includes(offer.to), onclick: (event) => this.acceptOffer(event) },
            `Premenovať aj ${inCases(using.length)}`),
          h("button", { type: "button", data: { offer: index }, onclick: (event) => this.dismissOffer(event) }, "Nechať tak")))
    }))
  }

  #renderCases() {
    const titles = this.#draftTitles()
    this.caseCountTarget.textContent = this.cases.length
    this.casesTarget.replaceChildren(...this.cases.map(testCase => {
      const missing = this.features.picker && titles != null ? testCase.expected.filter(title => !titles.includes(title)) : []
      const expected = !this.features.picker
        ? (testCase.expected.length > 0 ? testCase.expected.join(", ") : "žiadna, podnet prejde")
        : (testCase.expected.length > 0
          ? h("span", { class: "expected-checks" }, testCase.expected.map(title => missing.includes(title)
            ? h("span", { class: "expected-check missing", title: "Kontrola nie je v koncepte" }, title)
            : h("span", { class: "expected-check" }, title)))
          : "žiadna, podnet prejde")

      return h("article", { class: "test-case", id: `ai_prompt_test_case_${testCase.id}` },
        h("div", { class: "test-case-header" },
          h("h3", {}, testCase.name),
          h("button", { type: "button", class: "icon-button", title: "Spustiť (v prototype nie)", "aria-label": "Spustiť", disabled: true }, icon("play")),
          h("button", { type: "button", class: "icon-button", title: "Upraviť", "aria-label": "Upraviť", data: { id: testCase.id }, onclick: (event) => this.editTestCase(event) }, icon("pencil"))),
        h("dl", {},
          h("dt", {}, "Názov podnetu"), h("dd", {}, testCase.title),
          h("dt", {}, "Popis"), h("dd", { class: "proto-clamp" }, testCase.description),
          h("dt", {}, "Adresa"), h("dd", {}, testCase.address || "–"),
          h("dt", {}, "Očakávané kontroly"), h("dd", {}, expected)),
        missing.length > 0 && h("p", { class: "missing-note" },
          `${missing.map(quoted).join(", ")} v koncepte ${missing.length === 1 ? "nie je" : "nie sú"}, test neprejde.`))
    }))
  }

  #renderBanner() {
    if (!this.hasMissingBannerTarget) return

    const missing = this.#missing()
    const titles = this.#draftTitles() ?? []
    this.missingBannerTarget.hidden = missing.size === 0
    this.missingBannerTarget.replaceChildren(
      h("p", {}, h("strong", {}, "Testovacie prípady očakávajú kontroly, ktoré v koncepte nie sú."), " Tieto testy neprejdú."),
      h("ul", { class: "missing-list" }, [...missing].map(([title, using]) => {
        const guess = this.renames.get(title)
        return h("li", {},
          h("div", {}, h("strong", {}, quoted(title)), ` · ${expects(using.length)} ju ${cases(using.length)}`,
            h("span", { class: "hint missing-cases" }, using.map(testCase => testCase.name).join(" · "))),
          h("div", { class: "missing-actions" },
            h("select", { "aria-label": `Nahradiť ${title} za` },
              h("option", { value: "" }, "Nahradiť za…"),
              titles.map(other => h("option", { value: other, selected: other === guess }, other))),
            h("button", { type: "button", data: { title }, onclick: (event) => this.replaceMissing(event) }, "Nahradiť"),
            h("button", { type: "button", class: "danger", data: { title }, onclick: (event) => this.removeMissing(event) }, "Odobrať z prípadov")))
      })))
  }

  // --- helpers

  // The check titles of the draft, null when the draft cannot be read (no titles known: nothing is red).
  #draftTitles() {
    const parsed = parse(this.draft)
    return parsed.error ? null : unique(parsed.checks.map(check => check.title).filter(Boolean))
  }

  // title → the cases expecting it, for titles not in the draft
  #missing() {
    const titles = this.#draftTitles()
    const missing = new Map()
    if (titles == null) return missing
    for (const testCase of this.cases) {
      for (const title of testCase.expected) {
        if (!titles.includes(title)) missing.set(title, [...(missing.get(title) ?? []), testCase])
      }
    }
    return missing
  }

  #casesExpecting(title) {
    return this.cases.filter(testCase => testCase.expected.includes(title))
  }

  #renameInCases(from, to) {
    const using = this.#casesExpecting(from)
    for (const testCase of using) testCase.expected = unique(testCase.expected.map(title => title === from ? to : title))
    this.renames.delete(from)
    this.#flash(`${quoted(from)} je premenovaná na ${quoted(to)} ${inCases(using.length)}. Prípady sa uložili hneď, nemajú verzie ako koncept.`)
  }

  #problems({ error, checks }) {
    if (error) return [error]
    const titles = checks.map(check => check.title).filter(Boolean)
    return [
      ...checks.flatMap((check, index) => check.title ? [] : [`Kontrola č. ${index + 1} nemá názov.`]),
      ...checks.flatMap(check => check.title && !ACTIONS.includes(check.action) ? [`Kontrola „${check.title}“ nemá akciu back ani confirm.`] : []),
      ...unique(titles.filter((title, index) => titles.indexOf(title) !== index)).map(title => `Kontrola „${title}“ je tam viackrát.`)
    ]
  }

  #openCheckDialog(title, check) {
    const form = this.#checkForm()
    for (const field of FIELDS) form.elements[field].value = check[field] ?? ""
    this.editedTitle = check.title ?? null
    this.checkDialogTitleTarget.textContent = title
    if (this.features.renameInDialog) {
      this.renameTestsTarget.hidden = true
      this.renameTestsBoxTarget.checked = true
    }
    this.checkDialogTarget.showModal()
    form.elements.title.focus()
  }

  #checkForm() {
    return this.checkDialogTarget.querySelector("form#check_fields")
  }

  #plain(check) {
    return Object.fromEntries(FIELDS.map(field => [field, check[field]]))
  }

  #confirm(message, label, onConfirm) {
    this.confirmMessageTarget.replaceChildren(...[message].flat().filter(Boolean))
    const button = this.confirmDialogTarget.querySelector(".modal-footer .primary")
    button.replaceChildren(icon("trash-2"), ` ${label}`)
    this.onConfirm = onConfirm
    this.confirmDialogTarget.showModal()
  }

  #flash(message) {
    this.flashTarget.textContent = message
    this.flashTarget.hidden = false
    clearTimeout(this.flashTimer)
    this.flashTimer = setTimeout(() => { this.flashTarget.hidden = true }, 8000)
  }
}

// --- the checks dictionary, as app/javascript/controllers/prompt_checks_controller.js reads and writes it

function rules(text) {
  return text.split("\n").map(rule => rule.trim()).filter(Boolean)
}

function checkLines(check) {
  return [
    `Title: ${check.title}`,
    "Info:", "```", ...check.info.split("\n"), "```",
    ...(check.more_info.trim() ? [`More Info: ${check.more_info.trim()}`] : []),
    `Action: ${check.action}`,
    "Rules:",
    ...rules(check.rules).map(rule => `- ${rule}`)
  ]
}

function compose({ intro, headingLine, checks }) {
  const dictionary = checks.map(check => (check.source ?? checkLines(check)).join("\n")).join("\n\n---\n\n")
  return [...intro, headingLine, "", ...(checks.length > 0 ? [dictionary] : [])].join("\n") + "\n"
}

function parse(text) {
  const lines = text.split("\n")
  const heading = lines.findIndex(line => HEADING.test(line))
  const checks = []
  const result = (error) => ({ intro: lines.slice(0, heading), headingLine: lines[heading], checks: error ? [] : checks, error })
  const restore = "Obnovte inú verziu z histórie alebo zahoďte zmeny."
  if (heading === -1) return result(`Prompt nemá nadpis „## Checks dictionary“, pod ktorým sú kontroly. ${restore}`)

  const unknown = (index) => result(`Editor kontrol nerozumie riadku ${index + 1} v texte: „${lines[index]}“. ${restore}`)
  let i = heading + 1
  while (i < lines.length) {
    const line = lines[i]
    const check = checks.at(-1)
    let match

    if (line.trim() === "" || SEPARATOR.test(line)) {
      i++
      continue
    } else if ((match = line.match(/^Title:[ \t]*(.*?)[ \t]*$/))) {
      checks.push({ title: match[1], info: "", more_info: "", action: "", rules: "", start: i })
      i++
    } else if (!check) {
      return unknown(i)
    } else if (/^Info:[ \t]*$/.test(line)) {
      const closing = lines.indexOf("```", i + 2)
      if (lines[i + 1] !== "```" || closing === -1) return unknown(i)
      check.info = lines.slice(i + 2, closing).join("\n")
      i = closing + 1
    } else if ((match = line.match(/^(Info|More Info|Action):[ \t]*(.*?)[ \t]*$/))) {
      check[{ "Info": "info", "More Info": "more_info", "Action": "action" }[match[1]]] = match[2]
      i++
    } else if (/^Rules:[ \t]*$/.test(line)) {
      const found = []
      for (i++; lines[i]?.startsWith("- "); i++) found.push(lines[i].slice(2).trim())
      check.rules = found.join("\n")
    } else {
      return unknown(i)
    }
    checks.at(-1).end = i
  }

  for (const check of checks) check.source = lines.slice(check.start, check.end)
  return result(null)
}

// --- the app's line diff (prompt_playground_controller.js #diffLines)

function renderDiff(target, before, after, sameText) {
  target.replaceChildren()
  if (before === after) {
    target.textContent = sameText
    return
  }
  for (const { type, text } of diffLines(before, after)) {
    target.append(h("span", { class: `diff-line diff-${type}` }, { add: "+ ", del: "- ", same: "  ", gap: "" }[type] + text))
  }
}

function diffLines(before, after) {
  const a = before.split("\n")
  const b = after.split("\n")
  const lcs = Array.from({ length: a.length + 1 }, () => new Uint32Array(b.length + 1))
  for (let i = a.length - 1; i >= 0; i--) {
    for (let j = b.length - 1; j >= 0; j--) {
      lcs[i][j] = a[i] === b[j] ? lcs[i + 1][j + 1] + 1 : Math.max(lcs[i + 1][j], lcs[i][j + 1])
    }
  }

  const lines = []
  let i = 0
  let j = 0
  while (i < a.length || j < b.length) {
    if (i < a.length && j < b.length && a[i] === b[j]) {
      lines.push({ type: "same", text: a[i++] }); j++
    } else if (i < a.length && (j >= b.length || lcs[i + 1][j] >= lcs[i][j + 1])) {
      lines.push({ type: "del", text: a[i++] })
    } else {
      lines.push({ type: "add", text: b[j++] })
    }
  }

  const nearChange = lines.map((_, index) =>
    lines.slice(Math.max(0, index - DIFF_CONTEXT), index + DIFF_CONTEXT + 1).some(line => line.type !== "same"))
  return lines.reduce((shown, line, index) => {
    if (nearChange[index]) shown.push(line)
    else if (shown.at(-1)?.type !== "gap") shown.push({ type: "gap", text: "…" })
    return shown
  }, [])
}

const application = Application.start()
application.register("playground", PlaygroundController)
