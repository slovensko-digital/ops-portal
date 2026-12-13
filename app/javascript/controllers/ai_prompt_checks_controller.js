import { Controller } from "@hotwired/stimulus"
import { Turbo } from "@hotwired/turbo-rails"

const FIELDS = ["title", "info", "more_info", "action", "rules"]
const ACTIONS = ["back", "confirm"]
const HEADING = /^## Checks dictionary[ \t]*$/
const SEPARATOR = /^---[ \t]*$/
const ENABLED = /^Enabled:[ \t]*(true|false)[ \t]*$/

// The checks view of the generatechecks prompt in the prompt playground (ai-prompt-playground).
// The prompt text stays the only version: the view reads the intro (the text above
// "## Checks dictionary") and the checks of the dictionary under it, and writes every edit
// back into the text, as if typed. The text box is read-only for this prompt, the text is
// edited here. ai-prompt-views switches between the views. A text the view cannot read (a version saved
// before, a line it does not know) is fixed in the text box: it is editable until the view reads the text.
//
// The test cases expect checks by their title (ai-prompt-expected-checks on each case, the outlets): the view marks
// those the draft has no check for, shows next to each check how many cases expect it, offers to rename it
// in them when its title changes, and warns about them before publishing. The test case form picks checks
// from this view (ai-prompt-expected-checks-picker, checks).
//
// A check can be disabled (the Aktívna box in its dialog unticked): it stays in the text with an "Enabled: false" line,
// the portal leaves it out of the prompt it sends (Ai::GenerateChecks.without_disabled_checks), so the model never
// returns it. Every check has the line, a check without it is enabled and gets "Enabled: true" when the text is
// written. The test cases expecting a disabled check are marked like those expecting a missing one.
//
// More Info links a check to a page of the CMS root category (pages, title and path). The dialog picks it
// from any of them with a search (ai-prompt-page-picker, the outlet) and opens it, to see it is the right one. The CMS may change the path of a page: a link it has no
// page for is marked on the check and warned about above the page (missingPagesWarning, the id of the
// warning, it is with the page's flash messages), the dialog keeps it until another is picked.
//
// Writing the text, a check keeps the lines it has in it unless it was edited, so the diff
// shows just what changed, and the checks are separated by a --- line, added where missing.
// Its fields are separated by a blank line, added where missing too: markdown would join the
// lines of the fields into one paragraph (the markdown view, ai-prompt-views). An Enabled line is
// added under the title where missing.
//
// A check in the dictionary, as the model reads it:
//   Title: Vrak
//   Enabled: true | false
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
    "text", "editor", "intro", "list", "template", "count", "error", "errorMessage", "problems",
    "publishProblems", "publishWarning", "dialog", "dialogTitle", "form", "renameExpected", "renameExpectedBox", "renameExpectedLabel",
    "pageLink", "pageMissing", "activeBox"
  ]
  static values = { renameExpectedUrl: String, pages: Array, missingPagesWarning: String }
  static outlets = ["ai-prompt-expected-checks", "ai-prompt-page-picker"]

  connect() {
    this.render()
  }

  // After every change of the text: an edit in this view, the draft put in the box (on load, after a restore,
  // another admin's change). Any of them, the published version too, is written the way this view writes it,
  // so the --- lines between the checks, the blank lines between their fields and their Enabled lines are there before the draft
  // is saved. A published version written otherwise becomes a change of the draft as the page loads.
  render() {
    const parsed = this.#parse()
    if (!parsed.error && this.#compose(parsed) !== this.textTarget.value) {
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

  // The checks of the draft, null when the view cannot read the text.
  get checks() {
    const parsed = this.#parse()
    return parsed.error ? null : parsed.checks.map(({ title, action, disabled }) => ({ title, action, disabled }))
  }

  aiPromptExpectedChecksOutletConnected() {
    this.#renderExpected()
  }

  aiPromptExpectedChecksOutletDisconnected() {
    this.#renderExpected()
  }

  // The check dialog offers to rename the check in the test cases that expect it.
  titleChanged() {
    const title = this.formTarget.elements.title.value.trim()
    const expecting = this.editedTitle ? this.#casesExpecting(this.editedTitle) : []

    this.renameExpectedTarget.hidden = expecting.length === 0 || title === "" || title === this.editedTitle
    this.renameExpectedLabelTarget.textContent = `Premenovať aj ${inTestCases(expecting.length)}`
    this.renameExpectedLabelTarget.title = expecting.map(testCase => testCase.nameValue).join(" · ")
  }

  // The Opraviť v texte button of the error (ai-prompt-views shows the Text view): the line the view does not
  // understand selected in the text box, to fix it there.
  showError() {
    const { errorLine } = this.#parse()
    this.textTarget.focus()
    if (errorLine === undefined) return

    const lines = this.textTarget.value.split("\n")
    const start = lines.slice(0, errorLine).reduce((offset, line) => offset + line.length + 1, 0)
    this.textTarget.setSelectionRange(start, start + lines[errorLine].length)
  }

  // The page picked in the check dialog: the link to open it, the warning when the CMS has no such page.
  pageChanged() {
    const link = this.formTarget.elements.more_info.value
    this.pageLinkTarget.hidden = link === ""
    this.pageLinkTarget.href = link
    this.pageMissingTarget.hidden = link === "" || this.#pageFound(link)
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
    const parsed = this.#parse()
    const edited = parsed.checks[this.editedIndex]
    const check = { ...Object.fromEntries(FIELDS.map(field => [field, this.formTarget.elements[field].value])), disabled: !this.activeBoxTarget.checked }
    const renameExpected = !this.renameExpectedTarget.hidden && this.renameExpectedBoxTarget.checked
    this.dialogTarget.close()

    if (edited == null) {
      this.#write({ ...parsed, checks: [...parsed.checks, check] })
    } else if (FIELDS.some(field => this.#normalized(edited)[field] !== this.#normalized(check)[field])) {
      this.#write({ ...parsed, checks: parsed.checks.with(this.editedIndex, check) })
      if (renameExpected) this.#renameExpected(edited.title, check.title.trim())
    } else if (edited.disabled !== check.disabled) {
      this.#write({ ...parsed, checks: parsed.checks.with(this.editedIndex, this.#withEnabled(edited, !check.disabled)) })
    }
  }

  // Asks in the admin's confirm modal first (admin-confirm).
  async remove(event) {
    const button = event.currentTarget
    const index = this.#index(event)
    const title = this.#parse().checks[index].title
    const expecting = this.#casesExpecting(title).length
    const message = [
      `Naozaj odstrániť kontrolu ${title || "bez názvu"}?`,
      expecting > 0 && `${capitalize(expectedBy(expecting))}, ostane v ${expecting === 1 ? "ňom" : "nich"} červená.`
    ].filter(Boolean).join(" ")
    if (await Turbo.config.forms.confirm(message, button)) this.#remove(index)
  }

  #remove(index) {
    const parsed = this.#parse()
    this.#write({ ...parsed, checks: parsed.checks.toSpliced(index, 1) })
  }

  // Writes the text as if typed in the text box: the playground saves it, render shows it.
  // A check from the text has its lines (source), an edited or new one is written anew.
  #write(parsed) {
    this.textTarget.value = this.#compose(parsed)
    this.textTarget.dispatchEvent(new Event("input", { bubbles: true }))
  }

  #compose({ intro, headingLine, checks }) {
    const dictionary = checks.map(check => (check.source ?? this.#fields(check)).map(lines => lines.join("\n")).join("\n\n"))
      .join("\n\n---\n\n")
    return [...intro, headingLine, "", ...(checks.length > 0 ? [dictionary] : [])].join("\n") + "\n"
  }

  #renderChecks(parsed) {
    this.errorTarget.hidden = !parsed.error
    this.errorMessageTarget.textContent = parsed.error ?? ""
    this.editorTarget.hidden = Boolean(parsed.error)
    this.textTarget.readOnly = !parsed.error

    this.listTarget.replaceChildren(...parsed.checks.map((check, index) => this.#item(check, index)))
    const disabled = parsed.checks.filter(check => check.disabled).length
    this.countTarget.textContent = [parsed.checks.length, disabled > 0 && disabledCount(disabled)].filter(Boolean).join(" · ")

    document.getElementById(this.missingPagesWarningValue).hidden = !parsed.checks.some(check => {
      const link = check.more_info.trim()
      return link !== "" && !this.#pageFound(link)
    })

    const problems = this.#problems(parsed)
    for (const target of [this.problemsTarget, this.publishProblemsTarget]) {
      target.replaceChildren(...problems.map(problem => Object.assign(document.createElement("li"), { textContent: problem })))
      target.hidden = problems.length === 0
    }
    this.#renderExpected(parsed)
  }

  // The checks the test cases expect against the draft: marked on the cases, counted next to the checks and
  // listed in the publish modal when the draft has no such check or it is disabled. A text the view cannot read
  // marks nothing.
  #renderExpected(parsed = this.#parse()) {
    const titles = parsed.error ? null : parsed.checks.map(check => check.title)
    const disabled = parsed.checks.filter(check => check.disabled).map(check => check.title)
    for (const testCase of this.aiPromptExpectedChecksOutlets) testCase.mark(titles, disabled)

    for (const item of this.listTarget.children) {
      const usage = item.querySelector("[data-check-usage]")
      const expecting = this.#casesExpecting(parsed.checks[item.dataset.index]?.title).length
      usage.hidden = expecting === 0
      usage.textContent = testCases(expecting)
    }

    const failing = Map.groupBy(
      this.aiPromptExpectedChecksOutlets.flatMap(testCase =>
        titles ? testCase.titlesValue.filter(title => !titles.includes(title) || disabled.includes(title)).map(title => ({ title, testCase })) : []),
      ({ title }) => title
    )
    const list = document.createElement("ul")
    list.append(...[...failing].map(([title, entries]) =>
      Object.assign(document.createElement("li"), {
        textContent: `„${title}“${disabled.includes(title) ? " (vypnutá)" : ""}: ${entries.map(({ testCase }) => testCase.nameValue).join(", ")}`
      })))
    const anyMissing = [...failing.keys()].some(title => !titles.includes(title))
    const anyDisabled = [...failing.keys()].some(title => disabled.includes(title))
    const which = [anyMissing && "v koncepte nie sú", anyDisabled && "sú v koncepte vypnuté"].filter(Boolean).join(" alebo ")
    this.publishWarningTarget.hidden = failing.size === 0
    this.publishWarningTarget.replaceChildren(
      Object.assign(document.createElement("p"), { textContent: `Testovacie prípady očakávajú kontroly, ktoré ${which}. Publikovať sa dá, ale tieto testy neprejdú:` }),
      list
    )
  }

  #casesExpecting(title) {
    return title ? this.aiPromptExpectedChecksOutlets.filter(testCase => testCase.titlesValue.includes(title)) : []
  }

  // Saved right away: the test cases have no draft. The renamed cases come back as turbo streams.
  async #renameExpected(from, to) {
    const response = await fetch(this.renameExpectedUrlValue, {
      method: "POST",
      headers: {
        "Accept": "text/vnd.turbo-stream.html",
        "Content-Type": "application/json",
        "X-CSRF-Token": document.querySelector("meta[name=csrf-token]")?.content ?? ""
      },
      body: JSON.stringify({ from, to })
    })
    // when it fails, the cases still expect the old title and show it as missing
    if (response.ok) Turbo.renderStreamMessage(await response.text())
  }

  #item(check, index) {
    const item = this.templateTarget.content.firstElementChild.cloneNode(true)
    item.dataset.index = index
    item.querySelector("[data-check-title]").textContent = check.title
    const action = item.querySelector("[data-check-action]")
    action.textContent = check.action
    action.classList.toggle("back", check.action === "back")
    item.classList.toggle("disabled", check.disabled)
    item.querySelector("[data-check-disabled]").hidden = !check.disabled
    item.querySelector("[data-check-rules]").textContent = this.#rules(check.rules).join(" · ")

    const link = check.more_info.trim()
    const page = item.querySelector("[data-check-link-page]")
    item.querySelector("[data-check-link]").hidden = link === ""
    page.textContent = link
    page.href = link
    item.querySelector("[data-check-link-missing]").hidden = link === "" || this.#pageFound(link)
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

  #pageFound(link) {
    return this.#page(link) != null
  }

  #page(link) {
    return this.pagesValue.find(page => page.path === link)
  }

  #openDialog(title, check) {
    for (const field of FIELDS) this.formTarget.elements[field].value = check[field] ?? ""
    this.activeBoxTarget.checked = !check.disabled
    this.aiPromptPagePickerOutlet.load(check.more_info?.trim() ?? "")
    this.pageChanged()
    this.editedTitle = check.title ?? null
    this.renameExpectedTarget.hidden = true
    this.renameExpectedBoxTarget.checked = true
    this.dialogTitleTarget.textContent = title
    this.dialogTarget.showModal()
    this.formTarget.elements.title.focus()
  }

  // Only the Enabled line of the check changes, its other lines stay as they are.
  #withEnabled(check, enabled) {
    const source = check.source.map(lines => lines.length === 1 && ENABLED.test(lines[0]) ? [enabledLine(enabled)] : lines)
    return { ...check, disabled: !enabled, source }
  }

  #index(event) {
    return Number(event.currentTarget.closest("[data-index]").dataset.index)
  }

  // The lines of each field of the check in the dictionary.
  #fields(check) {
    return [
      [`Title: ${check.title}`],
      [enabledLine(!check.disabled)],
      ["Info:", "```", ...check.info.split("\n"), "```"],
      ...(check.more_info.trim() ? [[`More Info: ${check.more_info.trim()}`]] : []),
      [`Action: ${check.action}`],
      ["Rules:", ...this.#rules(check.rules).map(rule => `- ${rule}`)]
    ]
  }

  // The check as the dialog shows it, to tell whether saving it changed anything.
  #normalized(check) {
    return { ...check, info: check.info.replaceAll("\r\n", "\n"), more_info: check.more_info.trim(), rules: this.#rules(check.rules).join("\n") }
  }

  #rules(rules) {
    return rules.split("\n").map(rule => rule.trim()).filter(Boolean)
  }

  // The intro (its lines), the heading line and the checks, each with the lines of its fields it has in
  // the text (source). error: why the view cannot show the checks, errorLine: the index of the line it does not
  // understand. Such a text comes from a version in the history or a published version saved before, it is fixed
  // in the text box.
  #parse() {
    const lines = this.textTarget.value.split("\n")
    const heading = lines.findIndex(line => HEADING.test(line))
    const checks = []
    const result = (error, errorLine) => ({ intro: lines.slice(0, heading), headingLine: lines[heading], checks: error ? [] : checks, error, errorLine })
    const restore = "Opravte ho v texte, obnovte inú verziu z histórie alebo zahoďte zmeny."
    if (heading === -1) return result(`Prompt nemá nadpis „## Checks dictionary“, pod ktorým sú kontroly. ${restore}`)

    const unknown = (index) => result(`Editor kontrol nerozumie riadku ${index + 1} v texte: „${lines[index]}“. ${restore}`, index)
    let i = heading + 1
    while (i < lines.length) {
      const line = lines[i]
      const check = checks.at(-1)
      const start = i
      let match

      if (line.trim() === "" || SEPARATOR.test(line)) {
        i++
        continue
      } else if ((match = line.match(/^Title:[ \t]*(.*?)[ \t]*$/))) {
        checks.push({ title: match[1], info: "", more_info: "", action: "", rules: "", disabled: false, source: [] })
        i++
      } else if (!check) {
        return unknown(i)
      } else if ((match = line.match(ENABLED))) {
        check.disabled = match[1] === "false"
        i++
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
      checks.at(-1).source.push(lines.slice(start, i))
    }

    // a check without an Enabled line is enabled, the line is added under its title
    for (const check of checks) {
      if (!check.source.some(lines => lines.length === 1 && ENABLED.test(lines[0]))) check.source.splice(1, 0, [enabledLine(true)])
    }
    return result(null)
  }
}

function enabledLine(enabled) {
  return `Enabled: ${enabled}`
}

// 1 testovací prípad, 2–4 testovacie prípady, 5 and more testovacích prípadov
function testCases(count) {
  if (count === 1) return "1 testovací prípad"
  if (count >= 2 && count <= 4) return `${count} testovacie prípady`
  return `${count} testovacích prípadov`
}

// 1 vypnutá, 2–4 vypnuté, 5 and more vypnutých
function disabledCount(count) {
  if (count === 1) return "1 vypnutá"
  if (count >= 2 && count <= 4) return `${count} vypnuté`
  return `${count} vypnutých`
}

function inTestCases(count) {
  return count === 1 ? "v 1 testovacom prípade" : `v ${count} testovacích prípadoch`
}

// "očakáva ju 1 testovací prípad", "očakávajú ju 2 testovacie prípady", "očakáva ju 5 testovacích prípadov"
function expectedBy(count) {
  return `${count >= 2 && count <= 4 ? "očakávajú" : "očakáva"} ju ${testCases(count)}`
}

function capitalize(text) {
  return text.charAt(0).toUpperCase() + text.slice(1)
}
