import { Controller } from "@hotwired/stimulus"

const FIELDS = ["title", "info", "more_info", "action", "rules"]
const ACTIONS = ["back", "confirm"]
const HEADING = /^## Checks dictionary[ \t]*$/
const SEPARATOR = /^---[ \t]*$/

// The checks view of the generatechecks prompt in the prompt playground (prompt-playground).
// The prompt text stays the only version: the view reads the intro (the text above
// "## Checks dictionary") and the checks of the dictionary under it, and writes every edit
// back into the text, as if typed. The text box is read-only for this prompt, the text is
// edited here.
//
// Writing the text, a check keeps the lines it has in it unless it was edited, so the diff
// shows just what changed, and the checks are separated by a --- line, added where missing.
//
// A check in the dictionary, as the model reads it:
//   Title: Vrak
//   Info:
//   ```
//   text for the citizen
//   ```
//   More Info: /podnet-tykajuci-sa-vraku   (optional)
//   Action: back | confirm
//   Rules:
//   - one rule per line
export default class extends Controller {
  static targets = [
    "text", "textButton", "checksButton", "view", "editor", "intro", "list", "template", "count", "error", "problems",
    "publishProblems", "dialog", "dialogTitle", "form"
  ]
  static values = { storageKey: String }

  connect() {
    this.#showView(localStorage.getItem(this.storageKeyValue) ?? "checks")
  }

  showText() {
    this.#showView("text")
  }

  showChecks() {
    this.#showView("checks")
  }

  // After every change of the text: an edit in this view, a snapshot restored, the published version loaded,
  // the edited text read from localStorage. Any of them but the published version is written the way this
  // view writes it, so the --- lines between the checks are there before it is snapshotted. The published
  // version is the text box's default value, as the page rendered it.
  render() {
    const parsed = this.#parse()
    if (!parsed.error && this.textTarget.value !== this.textTarget.defaultValue && this.#compose(parsed) !== this.textTarget.value) {
      this.#write(parsed) // renders again
      return
    }

    const intro = parsed.error ? "" : parsed.intro.join("\n")
    // set only when it changed, so the caret stays where the intro is being typed
    if (this.introTarget.value !== intro) {
      this.introTarget.value = intro
      this.dispatch("intro", { target: this.introTarget }) // the box fits the text (autogrow)
    }
    this.#renderChecks(parsed)
  }

  updateIntro() {
    const intro = this.introTarget.value === "" ? [] : this.introTarget.value.split("\n")
    this.#write({ ...this.#parse(), intro })
  }

  add() {
    this.editedIndex = null
    this.#openDialog("Nová kontrola", { action: "confirm" })
  }

  edit(event) {
    this.editedIndex = this.#index(event)
    const check = this.#parse().checks[this.editedIndex]
    this.#openDialog(`Upraviť kontrolu: ${check.title}`, check)
  }

  save(event) {
    event.preventDefault()
    const check = Object.fromEntries(FIELDS.map(field => [field, this.formTarget.elements[field].value]))
    const parsed = this.#parse()
    const edited = parsed.checks[this.editedIndex]
    this.dialogTarget.close()

    if (edited == null) {
      this.#write({ ...parsed, checks: [...parsed.checks, check] })
    } else if (FIELDS.some(field => this.#normalized(edited)[field] !== this.#normalized(check)[field])) {
      this.#write({ ...parsed, checks: parsed.checks.with(this.editedIndex, check) })
    }
  }

  // Asks in the playground's confirm modal first.
  remove(event) {
    const index = this.#index(event)
    const message = `Naozaj odstrániť kontrolu ${this.#parse().checks[index].title || "bez názvu"}?`
    this.dispatch("confirm", { detail: { message, onConfirm: () => this.#remove(index) } })
  }

  #remove(index) {
    const parsed = this.#parse()
    this.#write({ ...parsed, checks: parsed.checks.toSpliced(index, 1) })
  }

  #showView(view) {
    localStorage.setItem(this.storageKeyValue, view)
    this.textTarget.hidden = view !== "text"
    this.viewTarget.hidden = view !== "checks"
    this.textButtonTarget.setAttribute("aria-pressed", view === "text")
    this.checksButtonTarget.setAttribute("aria-pressed", view === "checks")
    this.render()
  }

  // Writes the text as if typed in the text box: the playground saves it, render shows it.
  // A check from the text has its lines (source), an edited or new one is written anew.
  #write(parsed) {
    this.textTarget.value = this.#compose(parsed)
    this.textTarget.dispatchEvent(new Event("input", { bubbles: true }))
  }

  #compose({ intro, headingLine, checks }) {
    const dictionary = checks.map(check => (check.source ?? this.#lines(check)).join("\n")).join("\n\n---\n\n")
    return [...intro, headingLine, "", ...(checks.length > 0 ? [dictionary] : [])].join("\n") + "\n"
  }

  #renderChecks(parsed) {
    this.errorTarget.hidden = !parsed.error
    this.errorTarget.textContent = parsed.error ?? ""
    this.editorTarget.hidden = Boolean(parsed.error)

    this.listTarget.replaceChildren(...parsed.checks.map((check, index) => this.#item(check, index)))
    this.countTarget.textContent = parsed.checks.length

    const problems = this.#problems(parsed)
    for (const target of [this.problemsTarget, this.publishProblemsTarget]) {
      target.replaceChildren(...problems.map(problem => Object.assign(document.createElement("li"), { textContent: problem })))
      target.hidden = problems.length === 0
    }
  }

  #item(check, index) {
    const item = this.templateTarget.content.firstElementChild.cloneNode(true)
    item.dataset.index = index
    item.querySelector("[data-check-title]").textContent = check.title
    const action = item.querySelector("[data-check-action]")
    action.textContent = check.action
    action.classList.toggle("back", check.action === "back")
    item.querySelector("[data-check-rules]").textContent = this.#rules(check.rules).join(" · ")
    return item
  }

  // What would make the wizard misbehave, in Slovak. Shown, it does not stop publishing.
  #problems({ error, checks }) {
    if (error) return [error]

    const titles = checks.map(check => check.title).filter(Boolean)
    return [
      ...checks.flatMap((check, index) => check.title ? [] : [`Kontrola č. ${index + 1} nemá názov.`]),
      ...checks.flatMap(check => check.title && !ACTIONS.includes(check.action) ? [`Kontrola „${check.title}“ nemá akciu back ani confirm.`] : []),
      ...[...new Set(titles.filter((title, index) => titles.indexOf(title) !== index))].map(title => `Kontrola „${title}“ je tam viackrát.`)
    ]
  }

  #openDialog(title, check) {
    for (const field of FIELDS) this.formTarget.elements[field].value = check[field] ?? ""
    this.dialogTitleTarget.textContent = title
    this.dialogTarget.showModal()
    this.formTarget.elements.title.focus()
  }

  #index(event) {
    return Number(event.currentTarget.closest("[data-index]").dataset.index)
  }

  // The lines of the check in the dictionary.
  #lines(check) {
    return [
      `Title: ${check.title}`,
      "Info:", "```", ...check.info.split("\n"), "```",
      ...(check.more_info.trim() ? [`More Info: ${check.more_info.trim()}`] : []),
      `Action: ${check.action}`,
      "Rules:",
      ...this.#rules(check.rules).map(rule => `- ${rule}`)
    ]
  }

  // The check as the dialog shows it, to tell whether saving it changed anything.
  #normalized(check) {
    return { ...check, info: check.info.replaceAll("\r\n", "\n"), more_info: check.more_info.trim(), rules: this.#rules(check.rules).join("\n") }
  }

  #rules(rules) {
    return rules.split("\n").map(rule => rule.trim()).filter(Boolean)
  }

  // The intro (its lines), the heading line and the checks, each with the lines it has in the text
  // (source). error: why the view cannot show the checks. The text box is read-only, such a text
  // comes from a snapshot or a published version saved before.
  #parse() {
    const lines = this.textTarget.value.split("\n")
    const heading = lines.findIndex(line => HEADING.test(line))
    const checks = []
    const result = (error) => ({ intro: lines.slice(0, heading), headingLine: lines[heading], checks: error ? [] : checks, error })
    const restore = "Obnovte iný snapshot alebo načítajte publikovanú verziu."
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
        const rules = []
        for (i++; lines[i]?.startsWith("- "); i++) rules.push(lines[i].slice(2).trim())
        check.rules = rules.join("\n")
      } else {
        return unknown(i)
      }
      checks.at(-1).end = i
    }

    for (const check of checks) check.source = lines.slice(check.start, check.end)
    return result(null)
  }
}
