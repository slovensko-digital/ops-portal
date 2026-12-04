import { Controller } from "@hotwired/stimulus"
import { Turbo } from "@hotwired/turbo-rails"

// single runs wait in the request, the limit leaves the server threads for the others
const MAX_SINGLE_RUNS = 3
const POLL_INTERVAL = 1000
const DIFF_CONTEXT = 3
const AUTO_SNAPSHOT_INTERVAL = 5 * 60 * 1000
const CHECK_FIELDS = ["title", "info", "more_info", "action", "rules"]
const CHECKS_PLACEHOLDER = "{{ CHECKS }}"

// Admin prompt playground: runs the test cases against the edited prompt and the chosen
// model, one case in a request (Spustiť) or all of them in the background (Spustiť všetky testy),
// polling for their results. The edited prompt stays in localStorage until it is reset to the published version
// (the original value) or published.
//
// Snapshots: the baseline is the prompt as last saved to or restored from a snapshot. A prompt
// that differs from both the baseline and the published version has edits a snapshot does not hold yet.
//
// A version is the prompt text and its checks, { content, checks }: a prompt with checks
// (generatechecks) has them in the checks editor under the text, the others have none. Diffs and the
// copy show the text with the checks written in place of {{ CHECKS }}, as Ai::PromptCheck writes them.
export default class extends Controller {
  static targets = [
    "prompt", "model", "diff", "changed", "summary", "outcome", "runAll", "resetDialog",
    "snapshotNote", "snapshotDialog", "snapshotLabel", "snapshotDiff", "revertNotice", "restoreButton",
    "publishDialog", "publishDiff", "publishContent", "publishButton", "diffDialog", "snapshotsDialog",
    "confirmDialog", "confirmMessage", "count", "testCase", "testCaseDialog", "testCaseFrame", "testCaseTitle",
    "publishChecks", "checkList", "checkTemplate", "checksCount", "placeholderWarning", "checkDialog", "checkDialogTitle", "checkForm"
  ]
  static values = { original: Object, storageKey: String, latestSnapshot: Object, snapshotsUrl: String, testRunsUrl: String }

  connect() {
    const stored = this.#stored()
    this.#show(this.#version(stored.prompt) ?? this.originalValue)
    if (stored.model && [...this.modelTarget.options].some(option => option.value === stored.model)) {
      this.modelTarget.value = stored.model
    }
    this.baseline = this.#version(stored.baseline) ?? (this.hasLatestSnapshotValue ? this.latestSnapshotValue : this.originalValue)
    this.#updateChanged()
    this.singleRuns = 0
    this.slotWaiters = []
    this.autoSnapshotTimer = setInterval(() => this.autoSnapshot(), AUTO_SNAPSHOT_INTERVAL)
  }

  disconnect() {
    clearInterval(this.autoSnapshotTimer)
  }

  save() {
    const prompt = this.#isChanged() ? this.#current() : null
    localStorage.setItem(this.storageKeyValue, JSON.stringify({ prompt, model: this.modelTarget.value, baseline: this.baseline }))
    this.#updateChanged()
    this.renderDiff()
  }

  async snapshot(event) {
    const button = event.currentTarget
    const created = await this.#takeSnapshot("manual", this.snapshotNoteTarget.value)
    if (created == null) return

    this.snapshotNoteTarget.value = ""
    this.#flash(button, created ? "✔ Snapshot uložený" : "Rovnaký ako posledný snapshot")
  }

  async autoSnapshot() {
    if (this.#hasUnsavedEdits()) await this.#takeSnapshot("auto")
  }

  async openSnapshot(event) {
    const response = await fetch(event.currentTarget.dataset.url, { headers: { "Accept": "application/json" } })
    if (!response.ok) return

    this.pendingSnapshot = await response.json()
    const current = this.#current()
    const same = this.#same(this.pendingSnapshot, current)
    this.snapshotLabelTarget.textContent = this.pendingSnapshot.label
    this.#renderDiffInto(this.snapshotDiffTarget, this.#text(current), this.#text(this.pendingSnapshot), "Snapshot je rovnaký ako aktuálny prompt.")
    this.revertNoticeTarget.hidden = same || !this.#hasUnsavedEdits()
    this.restoreButtonTarget.disabled = same
    this.snapshotDialogTarget.showModal()
  }

  async restoreSnapshot() {
    const version = this.#version(this.pendingSnapshot)
    if (this.#hasUnsavedEdits() && await this.#takeSnapshot("revert") == null) return

    this.snapshotDialogTarget.close()
    this.snapshotsDialogTarget.close()
    this.#show(version)
    this.baseline = version
    this.save()
  }

  async snapshotAndReset() {
    if (await this.#takeSnapshot("live_reload") == null) return

    this.confirmReset()
  }

  // Copies the prompt as it is in the box with its checks written in, other placeholders included.
  async copy(event) {
    const button = event.currentTarget

    try {
      await navigator.clipboard.writeText(this.#text(this.#current()))
      this.#flash(button, "✔ Skopírované")
    } catch {
      this.promptTarget.select()
      this.#flash(button, "Kopírovanie zlyhalo, prompt je označený")
    }
  }

  // Asks first when the edits would be lost
  reset() {
    if (this.#isChanged()) {
      this.resetDialogTarget.showModal()
    } else {
      this.confirmReset()
    }
  }

  // The form in the dialog publishes the prompt in the box, it reloads the page with the new published version.
  openPublish() {
    const current = this.#current()
    this.publishContentTarget.value = current.content
    this.publishChecksTarget.value = JSON.stringify(current.checks)
    this.#renderDiffInto(this.publishDiffTarget, this.#text(this.originalValue), this.#text(current), "Prompt je rovnaký ako publikovaná verzia.")
    this.publishButtonTarget.disabled = !this.#isChanged()
    this.publishDialogTarget.showModal()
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

  confirmReset() {
    this.resetDialogTarget.close()
    this.#show(this.originalValue)
    this.save()
  }

  // The check modal edits a check of the list (editedCheck) or adds one when there is none.
  addCheck() {
    this.editedCheck = null
    this.#openCheckDialog("Nová kontrola", { action: "confirm" })
  }

  editCheck(event) {
    this.editedCheck = event.currentTarget.closest("[data-check]")
    const check = this.#readCheck(this.editedCheck)
    this.#openCheckDialog(`Upraviť kontrolu: ${check.title}`, check)
  }

  saveCheck(event) {
    event.preventDefault()
    const form = this.checkFormTarget
    const check = Object.fromEntries(CHECK_FIELDS.map(field => [field, form.elements[field].value]))

    if (this.editedCheck) {
      this.#fillCheck(this.editedCheck, check)
    } else {
      this.checkListTarget.append(this.#checkItem(check))
      this.#updateChecks()
    }
    this.checkDialogTarget.close()
    this.save()
  }

  removeCheck(event) {
    const item = event.currentTarget.closest("[data-check]")
    const title = item.querySelector("[data-field=title]").value || "bez názvu"
    this.#confirm(`Naozaj odstrániť kontrolu ${title}?`, () => {
      item.remove()
      this.#updateChecks()
      this.save()
    })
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
    this.diffDialogTarget.showModal()
    this.renderDiff()
  }

  openSnapshots() {
    this.snapshotsDialogTarget.showModal()
  }

  renderDiff() {
    if (!this.diffDialogTarget.open) return

    this.#renderDiffInto(this.diffTarget, this.#text(this.originalValue), this.#text(this.#current()), "Prompt je rovnaký ako publikovaná verzia.")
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
    const { content, checks } = this.#current()
    const body = new FormData()
    body.append("prompt", content)
    body.append("checks", JSON.stringify(checks))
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

  // true when a snapshot was created, false when the latest one already holds this prompt,
  // null when it failed
  async #takeSnapshot(reason, note = "") {
    const version = this.#current()
    const body = new FormData()
    body.append("content", version.content)
    body.append("checks", JSON.stringify(version.checks))
    body.append("reason", reason)
    body.append("note", note)

    try {
      const response = await fetch(this.snapshotsUrlValue, {
        method: "POST",
        headers: { "Accept": "text/vnd.turbo-stream.html", "X-CSRF-Token": this.#csrfToken() },
        body
      })
      if (!response.ok) throw new Error(`HTTP ${response.status}`)

      const created = response.status !== 204
      if (created) Turbo.renderStreamMessage(await response.text())
      this.baseline = version
      this.save()
      return created
    } catch (error) {
      console.error("Snapshot failed", error)
      return null
    }
  }

  #hasUnsavedEdits() {
    const current = this.#current()
    return !this.#same(current, this.baseline) && !this.#same(current, this.originalValue)
  }

  // Shows the label in place of the button's content for a moment, its icon included.
  #flash(button, label) {
    const original = button.innerHTML
    button.textContent = label
    setTimeout(() => { button.innerHTML = original }, 2000)
  }

  #isChanged() {
    return !this.#same(this.#current(), this.originalValue)
  }

  #updateChanged() {
    this.changedTarget.hidden = !this.#isChanged()
    if (this.hasPlaceholderWarningTarget) {
      this.placeholderWarningTarget.hidden = this.#checks().length === 0 || this.promptTarget.value.includes(CHECKS_PLACEHOLDER)
    }
  }

  #confirm(message, action) {
    this.pendingConfirm = action
    this.confirmMessageTarget.textContent = message
    this.confirmDialogTarget.showModal()
  }

  // The version in the editor.
  #current() {
    return { content: this.promptTarget.value, checks: this.#checks() }
  }

  #show({ content, checks }) {
    this.promptTarget.value = content
    if (!this.hasCheckListTarget) return

    this.checkListTarget.replaceChildren(...checks.map(check => this.#checkItem(check)))
    this.#updateChecks()
  }

  #checks() {
    if (!this.hasCheckListTarget) return []

    return [...this.checkListTarget.querySelectorAll("[data-check]")].map(item => this.#readCheck(item))
  }

  #readCheck(item) {
    return Object.fromEntries(CHECK_FIELDS.map(field => [field, item.querySelector(`[data-field=${field}]`).value]))
  }

  #checkItem(check) {
    const item = this.checkTemplateTarget.content.firstElementChild.cloneNode(true)
    this.#fillCheck(item, check)
    return item
  }

  // Puts the check's values in the item's fields and shows its title, action and rules.
  #fillCheck(item, check) {
    for (const field of CHECK_FIELDS) item.querySelector(`[data-field=${field}]`).value = check[field] ?? ""
    item.querySelector("[data-check-title]").textContent = check.title
    item.querySelector("[data-check-action]").textContent = check.action
    item.querySelector("[data-check-rules]").textContent = (check.rules ?? "").split("\n").map(rule => rule.trim()).filter(Boolean).join(" · ")
  }

  #openCheckDialog(title, check) {
    const form = this.checkFormTarget
    for (const field of CHECK_FIELDS) form.elements[field].value = check[field] ?? ""
    this.checkDialogTitleTarget.textContent = title
    this.checkDialogTarget.showModal()
    form.elements.title.focus()
  }

  #updateChecks() {
    if (this.hasChecksCountTarget) this.checksCountTarget.textContent = this.checkListTarget.children.length
  }

  // A version as the server or localStorage has it, with the checks' fields in one order so
  // versions compare by their JSON. A prompt stored before the checks were edited apart is a string.
  #version(value) {
    if (value == null) return null
    if (typeof value === "string") return { content: value, checks: this.originalValue.checks }

    const checks = (value.checks ?? []).map(check => Object.fromEntries(CHECK_FIELDS.map(field => [field, check[field] ?? ""])))
    return { content: value.content, checks }
  }

  #same(a, b) {
    return JSON.stringify(this.#version(a)) === JSON.stringify(this.#version(b))
  }

  // The content with the checks written in, the way Ai::PromptCheck#to_prompt writes them.
  #text(version) {
    const { content, checks } = this.#version(version)
    if (!content.includes(CHECKS_PLACEHOLDER)) return content

    const dictionary = checks.map(check => [
      `Title: ${check.title}`,
      "Info:\n```\n" + check.info + "\n```",
      ...(check.more_info.trim() ? [`More Info: ${check.more_info}`] : []),
      `Action: ${check.action}`,
      "Rules:",
      ...check.rules.split("\n").map(rule => rule.trim()).filter(Boolean).map(rule => `- ${rule}`)
    ].join("\n")).join("\n\n")
    return content.replaceAll(CHECKS_PLACEHOLDER, dictionary)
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
