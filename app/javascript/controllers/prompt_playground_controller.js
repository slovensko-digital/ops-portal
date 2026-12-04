import { Controller } from "@hotwired/stimulus"
import { Turbo } from "@hotwired/turbo-rails"

// single runs wait in the request, the limit leaves the server threads for the others
const MAX_SINGLE_RUNS = 3
const POLL_INTERVAL = 1000
const DIFF_CONTEXT = 3
// the draft is saved this long after the last keystroke
const SAVE_DELAY = 1000
// other admins' changes of the draft and a newly published version show up this often
const DRAFT_POLL_INTERVAL = 10 * 1000

// Admin prompt playground: runs the test cases against the draft and the chosen model, one case in a request
// (Spustiť) or all of them in the background (Spustiť všetky testy), polling for their results.
//
// The prompt box is the draft of the prompt, one for all admins (Ai::Prompt#save_draft!). It is saved as the
// admin types, based on the draft version the page has. When another admin saved the draft since, the save is
// refused and the conflict banner lets the admin keep their edit or take the saved draft; the other one goes to
// the history. The page polls the draft: another admin's change shows up in the box when this admin has nothing
// unsaved. The only status is the draft against the published version (original).
//
// The history dialog lists the versions of the draft (snapshots), shows the selected one against the draft or
// the version before it and restores it into the draft. Restoring, discarding the changes, naming a version and
// publishing are forms: the draft is saved first, the page reloads.
//
// generatechecks has a checks view of the text too (prompt-checks), it edits the text in the box.
export default class extends Controller {
  static targets = [
    "prompt", "model", "summary", "outcome", "runAll", "saveState", "conflict", "conflictMessage",
    "changed", "unchanged", "draftAction", "discardButton", "publishedLabel",
    "diffDialog", "diffTitle", "diffLegend", "diff", "discardDialog", "saveVersionDialog", "versionName", "saveVersionInfo",
    "publishDialog", "publishEditors", "publishDiff", "publishButton", "basedOn",
    "historyDialog", "snapshotRow", "snapshotLabel", "snapshotMeta", "compareButton", "snapshotLegend", "snapshotDiff",
    "restoreSnapshotId", "restoreHint", "restoreButton",
    "confirmDialog", "confirmMessage", "count", "testCase", "testCaseDialog", "testCaseFrame", "testCaseTitle"
  ]
  // original: the content of the published version, live: its id. draft: the draft as the server has it
  // (Admin::PromptSnapshotsHelper#prompt_draft_state), its content included at first.
  static values = {
    original: String, live: Object, draft: Object, userId: Number, storageKey: String, draftUrl: String, setAsideUrl: String,
    testRunsUrl: String
  }

  connect() {
    this.draft = this.draftValue
    if (this.draft.content !== this.promptTarget.value) this.#show(this.draft.content)
    // a prompt without test cases has no model to pick
    const { model } = this.#stored()
    if (this.hasModelTarget && model && [...this.modelTarget.options].some(option => option.value === model)) this.modelTarget.value = model

    this.conflict = null // the draft another admin saved, when this admin's save was refused
    this.saveFailed = false
    this.contents = new Map() // the content of the versions shown, and of the one before each, by id
    this.compare = "draft"
    this.#updateStatus()
    this.singleRuns = 0
    this.slotWaiters = []
    this.pollTimer = setInterval(() => this.poll(), DRAFT_POLL_INTERVAL)
    this.flushOnLeave = () => this.#flushOnLeave()
    window.addEventListener("pagehide", this.flushOnLeave)
  }

  disconnect() {
    clearInterval(this.pollTimer)
    window.removeEventListener("pagehide", this.flushOnLeave)
    this.#flushOnLeave()
  }

  // The box changed: typed, or written by the checks view.
  edit() {
    this.#updateStatus()
    this.renderDiff()
    if (this.conflict) return

    clearTimeout(this.saveTimer)
    this.saveTimer = setTimeout(() => this.#saveDraft(), SAVE_DELAY)
  }

  saveModel() {
    localStorage.setItem(this.storageKeyValue, JSON.stringify({ model: this.modelTarget.value }))
  }

  // Another admin's change of the draft and a newly published version. Also retries a failed save.
  async poll() {
    if (document.hidden) return

    try {
      const query = new URLSearchParams({ version: this.draft.version, published_id: this.liveValue.id })
      const response = await fetch(`${this.draftUrlValue}?${query}`, { headers: { "Accept": "application/json" } })
      if (!response.ok) throw new Error(`HTTP ${response.status}`)

      const { draft, published } = await response.json()
      if (published.id !== this.liveValue.id) this.#published(published)
      if (draft.version !== this.draft.version && !this.#unsaved() && !this.conflict && !this.saveTimer) {
        this.draft = draft
        this.#show(draft.content)
      } else if (draft.version === this.draft.version) {
        this.draft = { ...draft, content: this.draft.content }
      }
      if (this.saveFailed) this.#saveDraft()
      this.#updateStatus()
    } catch (error) {
      console.error("Draft poll failed", error)
    }
  }

  // --- conflict: another admin saved the draft while this one typed

  // The admin's edit becomes the draft, the other admin's goes to the history.
  async keepMine() {
    const theirs = this.conflict
    this.conflict = null
    await this.#saveDraft({ version: theirs.version, keepOverwritten: true })
  }

  // The other admin's draft stays, the admin's edit goes to the history.
  async keepTheirs() {
    const body = new FormData()
    body.append("content", this.promptTarget.value)
    body.append("newest_snapshot_id", this.#newestSnapshotId())
    try {
      const response = await fetch(this.setAsideUrlValue, { method: "POST", headers: this.#jsonHeaders(), body })
      if (!response.ok) throw new Error(`HTTP ${response.status}`)

      this.#renderStreams((await response.json()).streams)
    } catch (error) {
      console.error("Setting the edit aside failed", error)
      return
    }
    this.draft = this.conflict
    this.conflict = null
    this.#show(this.draft.content)
    this.#updateStatus()
  }

  compareConflict() {
    this.#openDiff("Súbeh v koncepte", `− koncept, ktorý uložil(a) ${this.conflict.by ?? "iný admin"}`, "+ vaše úpravy",
      this.conflict.content, this.promptTarget.value, "Sú rovnaké.")
  }

  // --- actions on the draft

  discard() {
    this.discardDialogTarget.showModal()
  }

  async openSaveVersion() {
    if (!await this.#saveDraft()) return

    this.versionNameTarget.value = ""
    this.saveVersionInfoTarget.textContent = "Koncept sa uloží do histórie pod týmto názvom. Vrátite sa k nemu cez Históriu."
    this.saveVersionDialogTarget.showModal()
  }

  async openPublish() {
    if (!await this.#saveDraft()) return

    const changed = this.#isChanged()
    const others = (this.draft.editors ?? []).filter(editor => editor.id !== this.userIdValue).map(editor => editor.name)
    this.publishEditorsTarget.hidden = !changed || others.length === 0
    this.publishEditorsTarget.replaceChildren("Koncept obsahuje aj zmeny, ktoré urobil(a) ",
      Object.assign(document.createElement("strong"), { textContent: others.join(", ") }), ". Publikujú sa všetky, pozrite si rozdiel.")
    this.#renderDiffInto(this.publishDiffTarget, this.originalValue, this.promptTarget.value, "Koncept je rovnaký ako publikovaná verzia, nie je čo publikovať.")
    this.publishButtonTarget.disabled = !changed
    this.publishDialogTarget.showModal()
  }

  // The forms on the draft (publish, name a version, restore, discard) send it as saved: the box is saved first,
  // its version goes along.
  async submitSaved(event) {
    const form = event.target
    if (form.dataset.saved) return

    event.preventDefault()
    if (!await this.#saveDraft()) return

    form.querySelectorAll("[data-draft-version]").forEach(input => { input.value = this.draft.version })
    form.dataset.saved = "true"
    // in the next task: with the draft saved already, this runs while the browser still dispatches the
    // admin's submit event, and the browser ignores a submit requested then
    setTimeout(() => form.requestSubmit())
  }

  // --- history

  // The newest version against the draft.
  openHistory() {
    this.compare = "draft"
    this.selected = null
    this.historyDialogTarget.showModal()
    this.snapshotRowTargets[0]?.querySelector("button").click()
  }

  async selectSnapshot(event) {
    const row = event.currentTarget.closest("[data-snapshot-id]")
    const id = Number(row.dataset.snapshotId)
    this.selectedId = id
    this.historyDialogTarget.querySelectorAll(".version").forEach(version => version.removeAttribute("aria-current"))
    event.currentTarget.setAttribute("aria-current", "true")
    this.snapshotLabelTarget.textContent = row.querySelector("[data-snapshot-label]").textContent
    this.snapshotMetaTarget.textContent = row.querySelector("[data-snapshot-meta]").textContent.replace(/\s+/g, " ").trim()
    this.restoreSnapshotIdTarget.value = id
    this.restoreButtonTarget.disabled = true
    this.snapshotDiffTarget.replaceChildren()

    const snapshot = await this.#snapshot(row)
    if (snapshot == null || this.selectedId !== id) return

    this.selected = snapshot
    this.#renderSnapshot()
  }

  compareWith({ params: { with: compare } }) {
    this.compare = compare
    this.#renderSnapshot()
  }

  #renderSnapshot() {
    this.compareButtonTargets.forEach(button => button.setAttribute("aria-pressed", button.dataset.promptPlaygroundWithParam === this.compare))
    if (!this.selected) return

    const { content, previous_content: previous } = this.selected
    const draft = this.promptTarget.value
    const legend = (before, after, what) => {
      this.snapshotLegendTarget.replaceChildren(Object.assign(document.createElement("span"), { className: "diff-del", textContent: before }), " ",
        Object.assign(document.createElement("span"), { className: "diff-add", textContent: after }), ` · ${what}`)
    }
    if (this.compare === "draft") {
      legend("− koncept", "+ táto verzia", "čo by zmenilo obnovenie")
      this.#renderDiffInto(this.snapshotDiffTarget, draft, content, "Táto verzia je rovnaká ako koncept.")
    } else if (previous == null) {
      legend("− predošlá verzia", "+ táto verzia", "čo sa v nej zmenilo")
      this.snapshotDiffTarget.textContent = "Prvá verzia, nie je s čím porovnať."
    } else {
      legend("− predošlá verzia", "+ táto verzia", "čo sa v nej zmenilo")
      this.#renderDiffInto(this.snapshotDiffTarget, previous, content, "Rovnaká ako predošlá verzia.")
    }
    const same = content === draft
    this.restoreHintTarget.textContent = same ? "Koncept je rovnaký ako táto verzia."
      : "Koncept sa najprv uloží do histórie, potom ho táto verzia nahradí pre všetkých adminov."
    this.restoreButtonTarget.disabled = same || this.conflict != null
  }

  // Copies the prompt as it is in the box, placeholders included.
  async copy(event) {
    const button = event.currentTarget

    try {
      await navigator.clipboard.writeText(this.promptTarget.value)
      this.#flash(button, "✔ Skopírované")
    } catch {
      this.promptTarget.select()
      this.#flash(button, "Kopírovanie zlyhalo, prompt je označený")
    }
  }

  // The add and edit links load the test case form into the frame in the test case modal.
  openTestCaseForm() {
    const form = this.testCaseFrameTarget.querySelector("form")
    if (!form) return

    this.testCaseTitleTarget.textContent = form.dataset.modalTitle
    if (!this.testCaseDialogTarget.open) this.testCaseDialogTarget.showModal()
  }

  // A saved case comes back as a turbo stream, a form with errors is rendered again in the frame.
  testCaseSaved(event) {
    if (event.detail.success) this.testCaseDialogTarget.close()
  }

  // Emptied so the next link loads the form again, even the same one.
  clearTestCaseForm() {
    this.testCaseFrameTarget.removeAttribute("src")
    this.testCaseFrameTarget.replaceChildren()
  }

  testCaseTargetConnected() {
    this.#updateCount()
  }

  testCaseTargetDisconnected() {
    this.#updateCount()
  }

  #updateCount() {
    if (this.hasCountTarget) this.countTarget.textContent = this.testCaseTargets.length
  }

  // Asks in the confirm modal before a form with data-confirm is submitted.
  confirmSubmit(event) {
    const form = event.target
    if (form.dataset.confirmed) return

    event.preventDefault()
    this.#confirm(form.dataset.confirm, () => {
      form.dataset.confirmed = "true"
      form.requestSubmit()
    })
  }

  confirmed() {
    this.confirmDialogTarget.close()
    this.pendingConfirm()
  }

  // The checks view asks before it removes a check.
  confirmRequested({ detail: { message, onConfirm } }) {
    this.#confirm(message, onConfirm)
  }

  // Waits for a free slot when MAX_SINGLE_RUNS cases already run.
  async runOne(event) {
    const testCase = event.target.closest("[data-run-url]")
    const restore = this.#busy(testCase.querySelector("[data-run-button]"))
    this.#showResult(testCase, "result-waiting", "Čaká, kým dobehnú spustené testy…")

    await this.#acquireRunSlot()
    try {
      await this.#run(testCase)
    } finally {
      this.#releaseRunSlot()
      restore()
    }
  }

  async runAll() {
    const testCases = this.testCaseTargets
    const restore = this.#busy(this.runAllTarget, "Vyhodnocujú sa testy…")
    testCases.forEach(testCase => this.#showRunning(testCase))

    try {
      const response = await fetch(this.testRunsUrlValue, {
        method: "POST",
        headers: { "Accept": "application/json", "X-CSRF-Token": this.#csrfToken() },
        body: this.#runBody()
      })
      if (!response.ok) throw new Error(`HTTP ${response.status}`)

      await this.#pollRun((await response.json()).url)
    } catch (error) {
      testCases
        .filter(testCase => !testCase.querySelector("[data-result] [data-status]"))
        .forEach(testCase => this.#showError(testCase, error.message))
    } finally {
      restore()
    }
  }

  outcomeTargetConnected() {
    this.#updateSummary()
  }

  outcomeTargetDisconnected() {
    this.#updateSummary()
  }

  openDiff() {
    this.#openDiff("Nepublikované zmeny", "− publikovaná verzia", "+ koncept", this.originalValue, this.promptTarget.value,
      "Koncept je rovnaký ako publikovaná verzia.")
  }

  // The open diff dialog follows the box, unless it shows a conflict.
  renderDiff() {
    if (!this.diffDialogTarget.open || this.diffShown?.title !== "Nepublikované zmeny") return

    this.openDiff()
  }

  #openDiff(title, del, add, before, after, sameText) {
    this.diffShown = { title }
    this.diffTitleTarget.textContent = title
    this.diffLegendTarget.replaceChildren(Object.assign(document.createElement("span"), { className: "diff-del", textContent: del }), " ",
      Object.assign(document.createElement("span"), { className: "diff-add", textContent: add }))
    this.#renderDiffInto(this.diffTarget, before, after, sameText)
    if (!this.diffDialogTarget.open) this.diffDialogTarget.showModal()
  }

  #renderDiffInto(target, before, after, sameText) {
    target.replaceChildren()
    if (before === after) {
      target.textContent = sameText
      return
    }

    for (const { type, text } of this.#diffLines(before, after)) {
      const line = document.createElement("span")
      line.className = `diff-line diff-${type}`
      line.textContent = { add: "+ ", del: "- ", same: "  ", gap: "" }[type] + text
      target.append(line)
    }
  }

  async #run(testCase) {
    this.#showRunning(testCase)

    try {
      const response = await fetch(testCase.dataset.runUrl, {
        method: "POST",
        headers: { "Accept": "text/vnd.turbo-stream.html", "X-CSRF-Token": this.#csrfToken() },
        body: this.#runBody()
      })
      if (!response.ok) throw new Error(`HTTP ${response.status}`)

      Turbo.renderStreamMessage(await response.text())
    } catch (error) {
      this.#showError(testCase, error.message)
    }
  }

  // Renders the results of the run as they come, until all of them are there.
  async #pollRun(url) {
    const delivered = []
    for (;;) {
      await new Promise(resolve => setTimeout(resolve, POLL_INTERVAL))

      const query = new URLSearchParams({ delivered: delivered.join(",") })
      const response = await fetch(`${url}?${query}`, { headers: { "Accept": "application/json" } })
      if (!response.ok) throw new Error(`HTTP ${response.status}`)

      const run = await response.json()
      delivered.push(...run.delivered)
      if (run.streams) Turbo.renderStreamMessage(run.streams)
      if (run.finished) return
    }
  }

  async #acquireRunSlot() {
    while (this.singleRuns >= MAX_SINGLE_RUNS) await new Promise(resolve => this.slotWaiters.push(resolve))
    this.singleRuns++
  }

  #releaseRunSlot() {
    this.singleRuns--
    this.slotWaiters.shift()?.()
  }

  #runBody() {
    const body = new FormData()
    body.append("prompt", this.promptTarget.value)
    body.append("model", this.modelTarget.value)
    return body
  }

  #csrfToken() {
    return document.querySelector("meta[name=csrf-token]")?.content ?? ""
  }

  #showRunning(testCase) {
    this.#showResult(testCase, "result-running", "Vyhodnocuje sa…")
  }

  #showResult(testCase, className, text) {
    const result = document.createElement("div")
    result.className = `result ${className}`
    result.innerHTML = '<span class="spinner" aria-hidden="true"></span> '
    result.append(text)
    testCase.querySelector("[data-result]").replaceChildren(result)
  }

  #showError(testCase, message) {
    const result = testCase.querySelector("[data-result]")
    result.innerHTML = '<div class="result result-error" data-status="error"><strong class="result-status">✘ Chyba</strong> <span></span></div>'
    result.querySelector("span").textContent = message
    this.#updateSummary()
  }

  // Disables the button and shows a spinner in it, returns a function that puts it back.
  // An icon button shows only the spinner.
  #busy(button, label = "") {
    const original = button.innerHTML
    button.disabled = true
    button.innerHTML = '<span class="spinner" aria-hidden="true"></span> '
    if (!button.classList.contains("icon-button")) button.append(label)
    return () => {
      button.disabled = false
      button.innerHTML = original
    }
  }

  #updateSummary() {
    const total = this.element.querySelectorAll("[data-run-url]").length
    const results = [...this.element.querySelectorAll("[data-result] [data-status]")]
    if (results.length === 0) {
      this.summaryTarget.textContent = ""
      return
    }

    const passed = results.filter(result => result.dataset.status === "pass").length
    const costs = results.map(result => result.dataset.cost).filter(Boolean).map(Number)
    const parts = [`Prešlo ${passed} z ${total}`]
    if (costs.length > 0) {
      const sum = costs.reduce((a, b) => a + b, 0)
      parts.push(`cena ${this.#usd(sum)}`, `≈ ${this.#usd(sum / costs.length * 1000)} za 1 000 podnetov`)
    }
    this.summaryTarget.textContent = parts.join(" · ")
  }

  #usd(amount) {
    return `${new Intl.NumberFormat("sk-SK", { maximumSignificantDigits: 3 }).format(amount)} $`
  }

  // Saves the box as the draft, after the save in progress. true when the draft holds the box, false when the
  // save was refused (conflict) or failed. version and keepOverwritten: keeping the edit in a conflict.
  #saveDraft(options = {}) {
    clearTimeout(this.saveTimer)
    this.saveTimer = null
    this.saving = (this.saving ?? Promise.resolve()).then(() => this.#sendDraft(options))
    return this.saving
  }

  async #sendDraft({ version = this.draft.version, keepOverwritten = false } = {}) {
    if (this.conflict) return false
    const content = this.promptTarget.value
    if (content === this.draft.content && !keepOverwritten) {
      this.#updateStatus()
      return true
    }

    this.#renderSaveState("saving")
    const body = new FormData()
    body.append("content", content)
    body.append("version", version)
    if (keepOverwritten) {
      body.append("keep_overwritten", "1")
      body.append("newest_snapshot_id", this.#newestSnapshotId())
    }
    try {
      const response = await fetch(this.draftUrlValue, { method: "PATCH", headers: this.#jsonHeaders(), body })
      if (response.status === 409) {
        this.conflict = (await response.json()).draft
        this.#updateStatus()
        return false
      }
      if (!response.ok) throw new Error(`HTTP ${response.status}`)

      const { draft, streams } = await response.json()
      this.#renderStreams(streams)
      this.draft = { ...draft, content }
      this.saveFailed = false
      this.#updateStatus()
      if (this.#unsaved()) return this.#sendDraft() // typed on while it was saved
      return true
    } catch (error) {
      console.error("Draft save failed", error)
      this.saveFailed = true
      this.#updateStatus()
      return false
    }
  }

  // Leaving the page with an edit not saved yet: saved without waiting for the answer.
  #flushOnLeave() {
    if (!this.#unsaved() || this.conflict) return

    const body = new FormData()
    body.append("_method", "patch")
    body.append("content", this.promptTarget.value)
    body.append("version", this.draft.version)
    fetch(this.draftUrlValue, { method: "POST", headers: this.#jsonHeaders(), body, keepalive: true })
  }

  // Another admin published a version: the status and the publish form follow it.
  #published({ id, label, content }) {
    this.liveValue = { id }
    this.originalValue = content
    this.basedOnTarget.value = id
    this.publishedLabelTarget.textContent = label
  }

  #unsaved() {
    return this.promptTarget.value !== this.draft.content
  }

  #isChanged() {
    return this.promptTarget.value !== this.originalValue
  }

  // The draft against the published version, how its save stands, the conflict.
  #updateStatus() {
    const changed = this.#isChanged()
    this.changedTarget.hidden = !changed
    this.unchangedTarget.hidden = changed
    this.discardButtonTarget.disabled = !changed
    this.draftActionTargets.forEach(button => {
      if (this.conflict) button.disabled = true
      else if (button !== this.discardButtonTarget && button !== this.restoreButtonTarget) button.disabled = false
    })
    this.#renderSaveState()
    this.#renderConflict()
    if (this.historyDialogTarget.open) this.#renderSnapshot()
  }

  #renderSaveState(state = null) {
    const target = this.saveStateTarget
    const strong = (text) => Object.assign(document.createElement("strong"), { textContent: text })
    if (this.conflict) {
      target.replaceChildren(strong("Neuložené"))
    } else if (this.saveFailed) {
      target.replaceChildren(strong("Koncept sa nepodarilo uložiť"), ", skúsi sa znova.")
    } else if (state === "saving" || this.#unsaved()) {
      target.replaceChildren("Ukladá sa…")
    } else if (this.draft.by_id != null && this.draft.by_id !== this.userIdValue) {
      target.replaceChildren("Koncept naposledy upravil(a) ", strong(this.draft.by ?? ""), ` ${this.draft.at ?? ""}`)
    } else {
      target.replaceChildren(this.draft.at ? `✓ Koncept uložený ${this.draft.at}` : "")
    }
  }

  #renderConflict() {
    this.conflictTarget.hidden = this.conflict == null
    if (this.conflict == null) return

    this.conflictMessageTarget.replaceChildren(
      Object.assign(document.createElement("strong"), { textContent: this.conflict.by ?? "Iný admin" }),
      ` uložil(a) koncept ${this.conflict.at ?? ""}, kým ste písali. Vaše úpravy sa zatiaľ neuložili. ` +
      "Vyberte, ktorý koncept ostane. Ten druhý sa uloží do histórie, nič sa nestratí.")
  }

  // Shows the label in place of the button's content for a moment, its icon included.
  #flash(button, label) {
    const original = button.innerHTML
    button.textContent = label
    setTimeout(() => { button.innerHTML = original }, 2000)
  }

  // The content of the version and of the one before it, fetched once. null when it failed.
  async #snapshot(row) {
    const id = Number(row.dataset.snapshotId)
    if (this.contents.has(id)) return this.contents.get(id)

    try {
      const response = await fetch(row.dataset.url, { headers: { "Accept": "application/json" } })
      if (!response.ok) throw new Error(`HTTP ${response.status}`)

      this.contents.set(id, await response.json())
      return this.contents.get(id)
    } catch (error) {
      console.error("Version failed to load", error)
      return null
    }
  }

  #newestSnapshotId() {
    return this.snapshotRowTargets[0]?.dataset.snapshotId ?? ""
  }

  #renderStreams(streams) {
    if (streams) Turbo.renderStreamMessage(streams)
  }

  #jsonHeaders() {
    return { "Accept": "application/json", "X-CSRF-Token": this.#csrfToken() }
  }

  #confirm(message, action) {
    this.pendingConfirm = action
    this.confirmMessageTarget.textContent = message
    this.confirmDialogTarget.showModal()
  }

  // Puts the text in the box, the checks view shows it too.
  #show(content) {
    this.promptTarget.value = content
    this.dispatch("replaced", { target: this.promptTarget })
  }

  #stored() {
    try {
      return JSON.parse(localStorage.getItem(this.storageKeyValue)) || {}
    } catch {
      return {}
    }
  }

  // Line diff from the longest common subsequence, with unchanged runs collapsed to
  // DIFF_CONTEXT lines around each change.
  #diffLines(before, after) {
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
      lines.slice(Math.max(0, index - DIFF_CONTEXT), index + DIFF_CONTEXT + 1).some(line => line.type !== "same")
    )
    return lines.reduce((shown, line, index) => {
      if (nearChange[index]) shown.push(line)
      else if (shown.at(-1)?.type !== "gap") shown.push({ type: "gap", text: "…" })
      return shown
    }, [])
  }
}
