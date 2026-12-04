import { Controller } from "@hotwired/stimulus"
import { Turbo } from "@hotwired/turbo-rails"

const CONCURRENCY = 4
const DIFF_CONTEXT = 3
const AUTO_SNAPSHOT_INTERVAL = 5 * 60 * 1000

// Admin prompt playground: runs the test cases against the edited prompt and the chosen
// model. The edited prompt stays in localStorage until it is reset to the published version
// (the original value) or published.
//
// Snapshots: the baseline is the prompt as last saved to or restored from a snapshot. A prompt
// that differs from both the baseline and the published version has edits a snapshot does not hold yet.
export default class extends Controller {
  static targets = [
    "prompt", "model", "diff", "changed", "summary", "outcome", "runAll", "resetDialog",
    "snapshotNote", "snapshotDialog", "snapshotLabel", "snapshotDiff", "revertNotice", "restoreButton",
    "publishDialog", "publishDiff", "publishContent", "publishButton", "diffDialog", "snapshotsDialog",
    "confirmDialog", "confirmMessage", "count", "testCase", "testCaseDialog", "testCaseFrame", "testCaseTitle"
  ]
  static values = { original: String, storageKey: String, latestSnapshot: String, snapshotsUrl: String }

  connect() {
    const stored = this.#stored()
    if (stored.prompt != null) this.promptTarget.value = stored.prompt
    if (stored.model && [...this.modelTarget.options].some(option => option.value === stored.model)) {
      this.modelTarget.value = stored.model
    }
    this.baseline = stored.baseline ?? (this.latestSnapshotValue || this.originalValue)
    this.#updateChanged()
    this.autoSnapshotTimer = setInterval(() => this.autoSnapshot(), AUTO_SNAPSHOT_INTERVAL)
  }

  disconnect() {
    clearInterval(this.autoSnapshotTimer)
  }

  save() {
    const prompt = this.#isChanged() ? this.promptTarget.value : null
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
    const same = this.pendingSnapshot.content === this.promptTarget.value
    this.snapshotLabelTarget.textContent = this.pendingSnapshot.label
    this.#renderDiffInto(this.snapshotDiffTarget, this.promptTarget.value, this.pendingSnapshot.content, "Snapshot je rovnaký ako aktuálny prompt.")
    this.revertNoticeTarget.hidden = same || !this.#hasUnsavedEdits()
    this.restoreButtonTarget.disabled = same
    this.snapshotDialogTarget.showModal()
  }

  async restoreSnapshot() {
    const { content } = this.pendingSnapshot
    if (this.#hasUnsavedEdits() && await this.#takeSnapshot("revert") == null) return

    this.snapshotDialogTarget.close()
    this.snapshotsDialogTarget.close()
    this.promptTarget.value = content
    this.baseline = content
    this.save()
  }

  async snapshotAndReset() {
    if (await this.#takeSnapshot("live_reload") == null) return

    this.confirmReset()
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
    const prompt = this.promptTarget.value
    this.publishContentTarget.value = prompt
    this.#renderDiffInto(this.publishDiffTarget, this.originalValue, prompt, "Prompt je rovnaký ako publikovaná verzia.")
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
    this.pendingForm = form
    this.confirmMessageTarget.textContent = form.dataset.confirm
    this.confirmDialogTarget.showModal()
  }

  confirmed() {
    this.confirmDialogTarget.close()
    this.pendingForm.dataset.confirmed = "true"
    this.pendingForm.requestSubmit()
  }

  confirmReset() {
    this.resetDialogTarget.close()
    this.promptTarget.value = this.originalValue
    this.save()
  }

  async runOne(event) {
    await this.#run(event.target.closest("[data-run-url]"))
  }

  async runAll() {
    const testCases = [...this.element.querySelectorAll("[data-run-url]")]
    const queue = [...testCases]
    const restore = this.#busy(this.runAllTarget, "Vyhodnocujú sa testy…")
    testCases.forEach(testCase => this.#showRunning(testCase))

    const worker = async () => {
      while (queue.length > 0) await this.#run(queue.shift())
    }
    await Promise.all(Array.from({ length: CONCURRENCY }, worker))

    restore()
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

    this.#renderDiffInto(this.diffTarget, this.originalValue, this.promptTarget.value, "Prompt je rovnaký ako publikovaná verzia.")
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
    const result = testCase.querySelector("[data-result]")
    const restore = this.#busy(testCase.querySelector("[data-run-button]"), "Vyhodnocuje sa…")
    this.#showRunning(testCase)

    const body = new FormData()
    body.append("prompt", this.promptTarget.value)
    body.append("model", this.modelTarget.value)

    try {
      const response = await fetch(testCase.dataset.runUrl, {
        method: "POST",
        headers: {
          "Accept": "text/vnd.turbo-stream.html",
          "X-CSRF-Token": document.querySelector("meta[name=csrf-token]")?.content ?? ""
        },
        body
      })
      if (!response.ok) throw new Error(`HTTP ${response.status}`)

      Turbo.renderStreamMessage(await response.text())
    } catch (error) {
      result.innerHTML = '<div class="result result-error" data-status="error"><strong class="result-status">✘ Chyba</strong> <span></span></div>'
      result.querySelector("span").textContent = error.message
      this.#updateSummary()
    } finally {
      restore()
    }
  }

  #showRunning(testCase) {
    testCase.querySelector("[data-result]").innerHTML =
      '<div class="result result-running"><span class="spinner" aria-hidden="true"></span> Vyhodnocuje sa…</div>'
  }

  // Disables the button and shows a spinner in it, returns a function that puts it back.
  // An icon button shows only the spinner.
  #busy(button, label) {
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
    const content = this.promptTarget.value
    const body = new FormData()
    body.append("content", content)
    body.append("reason", reason)
    body.append("note", note)

    try {
      const response = await fetch(this.snapshotsUrlValue, {
        method: "POST",
        headers: {
          "Accept": "text/vnd.turbo-stream.html",
          "X-CSRF-Token": document.querySelector("meta[name=csrf-token]")?.content ?? ""
        },
        body
      })
      if (!response.ok) throw new Error(`HTTP ${response.status}`)

      const created = response.status !== 204
      if (created) Turbo.renderStreamMessage(await response.text())
      this.baseline = content
      this.save()
      return created
    } catch (error) {
      console.error("Snapshot failed", error)
      return null
    }
  }

  #hasUnsavedEdits() {
    const prompt = this.promptTarget.value
    return prompt !== this.baseline && prompt !== this.originalValue
  }

  // Shows the label in place of the button's content for a moment, its icon included.
  #flash(button, label) {
    const original = button.innerHTML
    button.textContent = label
    setTimeout(() => { button.innerHTML = original }, 2000)
  }

  #isChanged() {
    return this.promptTarget.value !== this.originalValue
  }

  #updateChanged() {
    this.changedTarget.hidden = !this.#isChanged()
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
