// Option E: the prompt box is one shared draft per prompt, saved on the server as you type.
// There are only two things to compare: the draft and the published version. The history is a log of
// earlier drafts (saved by hand, automatically, before a restore, at publishing) to look at and restore.
// The server is faked in memory: this.server is what the database would hold.
import { Application, Controller } from "./stimulus.js"
import { ICONS } from "./icons.js"
import { ME, JANA, JANA_CHANGE, HISTORY, PUBLISHED_ID, SCENARIOS } from "./draft-data.js"

const DIFF_CONTEXT = 3
const SAVE_AFTER = 1200

function h(tag, attributes = {}, ...children) {
  const element = document.createElement(tag)
  for (const [name, value] of Object.entries(attributes)) {
    if (value == null || value === false) continue
    if (name === "data") Object.assign(element.dataset, value)
    else if (name === "html") element.innerHTML = value
    else element.setAttribute(name, value === true ? "" : value)
  }
  element.append(...children.flat().filter(child => child != null && child !== false))
  return element
}

const icon = (name) => h("span", { class: "icon", html: ICONS[name] })

function clock() {
  return new Date().toLocaleTimeString("sk-SK", { hour: "2-digit", minute: "2-digit" })
}

function today() {
  const now = new Date()
  return `${now.getDate()}. ${now.getMonth() + 1}. ${now.getFullYear()} ${clock()}`
}

class DraftController extends Controller {
  static targets = [
    "prompt", "saveState", "status", "published", "flash", "scenario", "conflict", "conflictText",
    "discardButton", "publishOpenButton",
    "diffDialog", "diffTitle", "diffLegend", "diff",
    "discardDialog",
    "saveDialog", "saveName", "saveInfo", "saveButton",
    "publishDialog", "publishEditors", "publishDiff", "publishNote", "publishButton",
    "historyDialog", "historyList", "historyDetail"
  ]

  connect() {
    this.history = structuredClone(HISTORY)
    this.publishedId = PUBLISHED_ID
    this.nextId = 6
    this.compareWith = "draft"
    this.scenario("mine")
  }

  // --- the note box

  pickScenario({ params: { name } }) {
    this.scenario(name)
  }

  scenario(name) {
    const { content, by, at, editors } = SCENARIOS[name]
    this.server = { content, by, at, editors: [...editors] }
    this.promptTarget.value = content
    this.saving = "saved"
    this.conflict = null
    this.janaOnNextSave = false
    clearTimeout(this.saveTimer)
    for (const button of this.scenarioTargets) button.setAttribute("aria-pressed", button.dataset.draftNameParam === name)
    this.update()
  }

  // Jana changes the draft while this page is open and nothing is waiting to be saved: the box follows.
  janaEdits() {
    if (this.saving !== "saved" || this.conflict) {
      this.janaOnNextSave = true
      return
    }
    this.#serverSave(JANA_CHANGE, JANA)
    this.promptTarget.value = JANA_CHANGE
    this.update()
    this.#flash(`${JANA} zmenila koncept o ${this.server.at}. Pole ukazuje jej zmeny.`)
  }

  // Jana's change reaches the server between your typing and its save: the save is refused.
  janaEditsWhileTyping() {
    this.janaOnNextSave = true
    this.promptTarget.focus()
    this.#flash("Teraz niečo napíšte do poľa. Kým sa to uloží, Jana zmení koncept.")
  }

  // --- state

  get draft() { return this.promptTarget.value }
  get published() { return this.#entry(this.publishedId) }
  #entry(id) { return this.history.find(entry => entry.id === Number(id)) }
  #changed() { return this.draft !== this.published.content }
  #title(entry) { return entry.name || entry.time }
  #meta(entry) {
    return [entry.name && entry.time, entry.reason, entry.author, `${entry.content.length.toLocaleString("sk-SK")} zn.`].filter(Boolean).join(" · ")
  }

  #serverSave(content, by) {
    this.server.content = content
    this.server.by = by
    this.server.at = clock()
    if (content !== this.published.content && !this.server.editors.includes(by)) this.server.editors.push(by)
  }

  // A history entry with the content, unless the newest entry holds it already.
  #record(content, reason, author, name = "") {
    if (this.history[0].content === content) return this.history[0]
    const entry = { id: this.nextId++, time: today(), reason, author, name, content }
    this.history.unshift(entry)
    return entry
  }

  // --- autosave

  input() {
    if (this.conflict) {
      this.update()
      return
    }
    this.saving = "pending"
    clearTimeout(this.saveTimer)
    this.saveTimer = setTimeout(() => this.#save(), SAVE_AFTER)
    this.update()
  }

  #save() {
    if (this.janaOnNextSave) {
      this.janaOnNextSave = false
      this.#serverSave(JANA_CHANGE, JANA)
      this.conflict = { theirs: JANA_CHANGE, by: JANA, at: this.server.at }
      this.saving = "conflict"
      this.update()
      return
    }
    this.#serverSave(this.draft, ME)
    this.saving = "saved"
    this.update()
  }

  // --- conflict: both versions are kept, the other one goes to the history

  keepMine() {
    const { theirs, by } = this.conflict
    this.#record(theirs, "prepísaná pri súbehu", by)
    this.conflict = null
    this.#serverSave(this.draft, ME)
    this.saving = "saved"
    this.update()
    this.#flash(`Koncept je váš. Verzia, ktorú uložil(a) ${by}, je v histórii.`)
  }

  takeTheirs() {
    const { theirs, by } = this.conflict
    this.#record(this.draft, "prepísaná pri súbehu", ME)
    this.conflict = null
    this.promptTarget.value = theirs
    this.saving = "saved"
    this.update()
    this.#flash(`Pole ukazuje koncept, ktorý uložil(a) ${by}. Vaše úpravy sú v histórii.`)
  }

  compareConflict() {
    const { theirs, by } = this.conflict
    this.#openDiff("Súbeh v koncepte", [`− koncept, ktorý uložil(a) ${by}`, "+ vaše úpravy"], theirs, this.draft, "Sú rovnaké.")
  }

  // --- rendering

  update() {
    this.#fit()
    this.#renderSaveState()
    this.#renderStatus()
    this.#renderConflict()
    this.publishedTarget.textContent = [this.published.publishedAt, this.published.publishedBy, this.#title(this.published)].filter(Boolean).join(" · ")
    this.discardButtonTarget.disabled = !this.#changed() || Boolean(this.conflict)
    this.publishOpenButtonTarget.disabled = Boolean(this.conflict)
    if (this.historyDialogTarget.open) this.#renderHistory()
  }

  #fit() {
    const textarea = this.promptTarget
    const style = getComputedStyle(textarea)
    textarea.style.height = "auto"
    textarea.style.height = `${textarea.scrollHeight + parseFloat(style.borderTopWidth) * 2 + 2 * parseFloat(style.lineHeight)}px`
  }

  #renderSaveState() {
    const state = this.saveStateTarget
    if (this.saving === "pending") {
      state.replaceChildren("Ukladá sa…")
    } else if (this.saving === "conflict") {
      state.replaceChildren(h("strong", {}, "Neuložené"))
    } else if (this.server.by === ME) {
      state.replaceChildren(`✓ Koncept uložený ${this.server.at}`)
    } else {
      state.replaceChildren("✓ Koncept naposledy upravila ", h("strong", {}, this.server.by), ` ${this.server.at}`)
    }
  }

  #renderStatus() {
    this.statusTarget.replaceChildren(this.#changed()
      ? h("button", { type: "button", class: "badge badge-button", title: "Rozdiel oproti publikovanej verzii", data: { action: "draft#openPublishedDiff" } },
        "Nepublikované zmeny")
      : h("span", { class: "badge badge-live" }, "Rovnaký ako publikovaná verzia"))
  }

  #renderConflict() {
    this.conflictTarget.hidden = !this.conflict
    if (!this.conflict) return
    this.conflictTextTarget.replaceChildren(
      h("strong", {}, this.conflict.by), ` zmenila koncept o ${this.conflict.at}, kým ste písali. Vaše úpravy sa zatiaľ neuložili. ` +
      "Vyberte, ktorý koncept ostane. Ten druhý sa uloží do histórie, nič sa nestratí.")
  }

  // --- diffs

  openPublishedDiff() {
    this.#openDiff("Nepublikované zmeny", ["− publikovaná verzia", "+ koncept"], this.published.content, this.draft, "Koncept je rovnaký ako publikovaná verzia.")
  }

  #openDiff(title, [del, add], before, after, sameText) {
    this.diffTitleTarget.textContent = title
    this.diffLegendTarget.replaceChildren(h("span", { class: "diff-del" }, del), " ", h("span", { class: "diff-add" }, add))
    this.#renderDiff(this.diffTarget, before, after, sameText)
    this.diffDialogTarget.showModal()
  }

  copy(event) {
    this.#flashButton(event.currentTarget, "✔ Skopírované")
  }

  // --- discard: the draft goes back to the published version

  discard() {
    this.discardDialogTarget.showModal()
  }

  confirmDiscard() {
    this.#record(this.draft, "pred zahodením konceptu", ME)
    this.promptTarget.value = this.published.content
    this.#serverSave(this.draft, ME)
    this.server.editors = []
    this.discardDialogTarget.close()
    this.update()
    this.#flash("Koncept je rovnaký ako publikovaná verzia. Zahodený koncept je v histórii.")
  }

  // --- save a named version

  openSave() {
    this.saveNameTarget.value = ""
    this.#renderSave()
    this.saveDialogTarget.showModal()
    this.saveNameTarget.focus()
  }

  updateSave() {
    this.#renderSave()
  }

  #renderSave() {
    const newest = this.history[0]
    this.saveInfoTarget.textContent = newest.content === this.draft
      ? `Koncept je rovnaký ako posledná verzia v histórii (${this.#title(newest)}), dostane tento názov.`
      : "Aktuálny koncept sa uloží do histórie pod týmto názvom. Môžete sa k nemu kedykoľvek vrátiť."
    this.saveButtonTarget.disabled = this.saveNameTarget.value.trim() === ""
  }

  saveVersion(event) {
    event.preventDefault()
    const name = this.saveNameTarget.value.trim()
    if (!name) return
    const entry = this.#record(this.draft, "uložená verzia", ME, name)
    entry.name = name
    this.saveDialogTarget.close()
    this.update()
    this.#flash(`✔ Verzia „${name}“ je v histórii.`)
  }

  // --- publish: always the draft

  openPublish() {
    this.publishNoteTarget.value = ""
    const others = this.server.editors.filter(editor => editor !== ME)
    this.publishEditorsTarget.hidden = !this.#changed() || others.length === 0
    this.publishEditorsTarget.replaceChildren("Koncept obsahuje aj zmeny, ktoré urobil(a) ", h("strong", {}, others.join(", ")),
      ". Pozrite si rozdiel, publikujú sa všetky.")
    this.#renderDiff(this.publishDiffTarget, this.published.content, this.draft, "Koncept je rovnaký ako publikovaná verzia, nie je čo publikovať.")
    this.publishButtonTarget.disabled = !this.#changed()
    this.publishDialogTarget.showModal()
  }

  publish() {
    if (!this.#changed()) return
    const entry = this.#record(this.draft, "publikovaná", ME, this.publishNoteTarget.value.trim())
    entry.name = this.publishNoteTarget.value.trim() || entry.name
    entry.publishedAt = today()
    entry.publishedBy = ME
    this.publishedId = entry.id
    this.server.editors = []
    this.publishDialogTarget.close()
    this.update()
    this.#flash("Koncept je publikovaný, produkcia ho posiela od teraz.")
  }

  // --- history

  openHistory() {
    this.selected = this.history[0].id
    this.compareWith = "draft"
    this.#renderHistory()
    this.historyDialogTarget.showModal()
  }

  selectEntry({ params: { id } }) {
    this.selected = id
    this.#renderHistory()
  }

  pickCompare({ params: { with: compareWith } }) {
    this.compareWith = compareWith
    this.#renderHistory()
  }

  #renderHistory() {
    this.historyListTarget.replaceChildren(...this.history.map(entry =>
      h("li", {}, h("button", { type: "button", class: "version", "aria-current": entry.id === this.selected ? "true" : null,
        data: { action: "draft#selectEntry", draftIdParam: entry.id } },
      h("span", { class: "version-title" }, h("strong", {}, this.#title(entry)),
        entry.id === this.publishedId && h("span", { class: "badge badge-live" }, "Publikovaná"),
        entry.id !== this.publishedId && entry.publishedAt && h("span", { class: "badge badge-saved" }, "bola publikovaná"),
        entry.content === this.draft && h("span", { class: "badge badge-unsaved" }, "= koncept")),
      h("span", { class: "hint" }, this.#meta(entry))))))

    const entry = this.#entry(this.selected)
    const index = this.history.indexOf(entry)
    const previous = this.history[index + 1]
    const same = entry.content === this.draft
    const diff = h("pre", { class: "diff" })
    if (this.compareWith === "draft") {
      this.#renderDiff(diff, this.draft, entry.content, "Táto verzia je rovnaká ako koncept.")
    } else if (previous) {
      this.#renderDiff(diff, previous.content, entry.content, "Rovnaká ako predošlá verzia.")
    } else {
      diff.textContent = "Prvá verzia, nie je s čím porovnať."
    }

    const toggle = (key, label) => h("button", { type: "button", "aria-pressed": String(this.compareWith === key),
      data: { action: "draft#pickCompare", draftWithParam: key } }, label)

    this.historyDetailTarget.replaceChildren(
      h("h3", {}, this.#title(entry)),
      h("p", { class: "hint" }, this.#meta(entry), entry.publishedAt && ` · publikovaná ${entry.publishedAt}`),
      h("div", { class: "compare-toggle", role: "group", "aria-label": "Porovnať s" }, h("span", { class: "hint" }, "Porovnať s:"),
        toggle("draft", "konceptom"), toggle("previous", "predošlou verziou")),
      h("p", { class: "hint" }, this.compareWith === "draft"
        ? [h("span", { class: "diff-del" }, "− koncept"), " ", h("span", { class: "diff-add" }, "+ táto verzia"), " · čo by zmenilo obnovenie"]
        : [h("span", { class: "diff-del" }, "− predošlá verzia"), " ", h("span", { class: "diff-add" }, "+ táto verzia"), " · čo sa v nej zmenilo"]),
      diff,
      h("div", { class: "version-actions" },
        h("span", { class: "hint" }, same ? "Koncept je rovnaký ako táto verzia." : "Koncept sa najprv uloží do histórie, potom ho táto verzia nahradí pre všetkých adminov."),
        h("button", { type: "button", class: "primary push-right", disabled: same || Boolean(this.conflict), data: { action: "draft#restore" } },
          icon("rotate-ccw"), "Obnoviť do konceptu")))
  }

  restore() {
    const entry = this.#entry(this.selected)
    this.#record(this.draft, "pred obnovením", ME)
    this.promptTarget.value = entry.content
    this.#serverSave(entry.content, ME)
    if (entry.content === this.published.content) this.server.editors = []
    this.historyDialogTarget.close()
    this.update()
    this.#flash(`Koncept je teraz verzia „${this.#title(entry)}“. Predošlý koncept je v histórii.` +
      (entry.content === this.published.content ? "" : " Produkcia ju začne posielať, až keď ju publikujete."))
  }

  // --- helpers

  #flash(message) {
    this.flashTarget.textContent = message
    this.flashTarget.hidden = false
    clearTimeout(this.flashTimer)
    this.flashTimer = setTimeout(() => { this.flashTarget.hidden = true }, 5000)
  }

  #flashButton(button, label) {
    const original = [...button.childNodes]
    button.textContent = label
    setTimeout(() => button.replaceChildren(...original), 2000)
  }

  #renderDiff(target, before, after, sameText) {
    target.replaceChildren()
    if (before === after) {
      target.textContent = sameText
      return
    }
    for (const { type, text } of diffLines(before, after)) {
      target.append(h("span", { class: `diff-line diff-${type}` }, { add: "+ ", del: "- ", same: "  ", gap: "" }[type] + text))
    }
  }
}

// The app's line diff (prompt_playground_controller.js #diffLines), as in app.js.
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
application.register("draft", DraftController)
