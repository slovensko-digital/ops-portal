// The prompt playground's prompt panel, its snapshots and publishing, with the server faked in memory.
// One controller for every option page, data-playground-variant-value picks the option:
//   current  today (0)
//   a        the status line shows the box against its snapshot too
//   b        a + publishing saves the box as a snapshot first, the note is required
//   c        a + any snapshot can be published, from the list or the publish dialog
//   c2       c without Rozdiel (the badge opens the diff); a box saved in its snapshot publishes that snapshot
//   c3       c2 with the Verzie dialog of d in place of the snapshots dialog
//   d        the snapshots dialog becomes Verzie: the box and the snapshots in one list, actions on each
import { Application, Controller } from "./stimulus.js"
import { ICONS } from "./icons.js"
import { ME, SNAPSHOTS, PUBLISHED_ID, SCENARIOS } from "./data.js"

const DIFF_CONTEXT = 3

// h("button", { class: "x", data: { action: "a#b" } }, "text", node) builds an element.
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

class PlaygroundController extends Controller {
  static targets = [
    "prompt", "status", "published", "flash", "scenario",
    "snapshotsDialog", "snapshotList", "snapshotNote",
    "snapshotDialog", "snapshotLabel", "snapshotDiff", "revertNotice", "restoreButton", "publishSnapshotButton",
    "diffDialog", "diffTitle", "diffLegend", "diff", "resetDialog",
    "publishDialog", "publishSource", "publishSelect", "publishBoxLabel", "publishInfo", "publishLegend", "publishDiff", "publishNote", "publishButton",
    "versionsDialog", "versionList", "versionDetail"
  ]
  static values = { variant: String }

  connect() {
    this.snapshots = structuredClone(SNAPSHOTS)
    this.publishedId = PUBLISHED_ID
    this.nextId = 6
    this.pub = { source: "box" }
    this.scenario("edited")
  }

  // --- the note box: which state the prompt box starts in

  pickScenario({ params: { name } }) {
    this.scenario(name)
  }

  scenario(name) {
    const { content, baseline } = SCENARIOS[name]
    this.promptTarget.value = content
    this.baselineId = baseline
    for (const button of this.scenarioTargets) button.setAttribute("aria-pressed", button.dataset.playgroundNameParam === name)
    this.update()
  }

  // --- state

  get box() { return this.promptTarget.value }
  get published() { return this.#snapshot(this.publishedId) }
  get baseline() { return this.#snapshot(this.baselineId) }
  get isNew() { return ["a", "b", "c", "c2", "c3", "d"].includes(this.variantValue) }
  get canPublishSnapshots() { return ["c", "c2", "c3"].includes(this.variantValue) }
  // C2, C3: a box with no changes since its snapshot is that snapshot
  get publishesSavedSnapshot() { return ["c2", "c3"].includes(this.variantValue) }

  #snapshot(id) { return this.snapshots.find(snapshot => snapshot.id === Number(id)) }
  #label(snapshot) { return [snapshot.time, snapshot.note].filter(Boolean).join(" · ") }
  #meta(snapshot) {
    return [snapshot.reason, snapshot.author, `${snapshot.content.length.toLocaleString("sk-SK")} zn.`].filter(Boolean).join(" · ")
  }
  #changed() { return this.box !== this.published.content }
  #unsaved() { return this.box !== this.baseline.content }
  // today's rule for the automatic snapshot before a restore
  #hasUnsavedEdits() { return this.#unsaved() && this.#changed() }

  #now() {
    const now = new Date()
    const time = now.toLocaleTimeString("sk-SK", { hour: "2-digit", minute: "2-digit" })
    return `${now.getDate()}. ${now.getMonth() + 1}. ${now.getFullYear()} ${time}`
  }

  // Like Ai::PromptSnapshot.take: nothing when the newest snapshot holds the box already.
  #take(reason, note = "") {
    if (this.snapshots[0].content === this.box) {
      this.baselineId = this.snapshots[0].id
      return null
    }
    const snapshot = { id: this.nextId++, time: this.#now(), reason, author: ME, note, content: this.box }
    this.snapshots.unshift(snapshot)
    this.baselineId = snapshot.id
    return snapshot
  }

  input() {
    this.update()
  }

  update() {
    this.#fit()
    this.#renderStatus()
    this.publishedTarget.textContent = [this.published.publishedAt, this.published.publishedBy, this.published.note].filter(Boolean).join(" · ")
    this.#renderSnapshotList()
    if (this.hasVersionsDialogTarget && this.versionsDialogTarget.open) this.#renderVersions()
  }

  #fit() {
    const textarea = this.promptTarget
    const style = getComputedStyle(textarea)
    textarea.style.height = "auto"
    textarea.style.height = `${textarea.scrollHeight + parseFloat(style.borderTopWidth) * 2 + 2 * parseFloat(style.lineHeight)}px`
  }

  // --- the line above the buttons

  #renderStatus() {
    const status = this.statusTarget
    const changed = this.#changed()
    const unsaved = this.#unsaved()
    const label = this.#label(this.baseline)

    if (this.variantValue === "current") {
      status.replaceChildren(h("span", { class: "badge" }, "Líši sa od publikovanej verzie"))
      status.hidden = !changed
      return
    }

    status.hidden = false
    if (this.variantValue === "d") {
      status.replaceChildren(h("button", { type: "button", class: "status-line", data: { action: "playground#openVersions" } },
        icon("history"),
        h("span", {}, `Východisko: snapshot ${label} · `,
          unsaved ? h("strong", {}, "neuložené zmeny") : "bez zmien", " · ",
          changed ? h("strong", {}, "líši sa od publikovanej") : "rovnaký ako publikovaná")))
      return
    }

    status.replaceChildren(...[
      changed
        ? h("button", { type: "button", class: "badge badge-button", title: "Rozdiel oproti publikovanej verzii", data: { action: "playground#openDiff" } }, "Líši sa od publikovanej verzie")
        : h("span", { class: "badge badge-live" }, "Rovnaký ako publikovaná verzia"),
      unsaved
        ? h("button", { type: "button", class: "badge badge-button badge-unsaved", title: "Rozdiel oproti snapshotu",
          data: { action: this.variantValue === "c3" ? "playground#openVersions" : "playground#diffWithBaseline" } }, `Neuložené zmeny od snapshotu ${label}`)
        : h("span", { class: "badge badge-saved" }, `Uložené v snapshote ${label}`),
      unsaved && h("button", { type: "button", class: "link-button", data: { action: "playground#quickSnapshot" } }, "Uložiť snapshot")
    ].filter(Boolean))
  }

  quickSnapshot() {
    this.#take("ručne")
    this.update()
    this.#flash("✔ Snapshot uložený")
  }

  // --- snapshots dialog (0, A, B, C)

  openSnapshots() {
    this.#renderSnapshotList()
    this.snapshotsDialogTarget.showModal()
  }

  #renderSnapshotList() {
    if (!this.hasSnapshotListTarget) return

    this.snapshotListTarget.replaceChildren(...this.snapshots.map(snapshot => {
      const live = snapshot.id === this.publishedId
      return h("li", { class: "snapshot" },
        h("div", {},
          h("strong", {}, this.#label(snapshot)),
          live && [" ", h("span", { class: "badge badge-live" }, "Publikovaná")],
          this.isNew && snapshot.id === this.baselineId && [" ", h("span", { class: "badge badge-base", title: "Snapshot, z ktorého vychádza prompt v poli" }, "Východisko")],
          h("div", { class: "hint" }, this.#meta(snapshot), snapshot.publishedAt && ` · publikovaná ${snapshot.publishedAt}`)),
        h("div", { class: "snapshot-actions" },
          h("button", { type: "button", data: { action: "playground#openSnapshot", playgroundIdParam: snapshot.id } }, "Porovnať / obnoviť"),
          this.canPublishSnapshots && !live &&
            h("button", { type: "button", data: { action: "playground#publishSnapshot", playgroundIdParam: snapshot.id } }, icon("upload"), "Publikovať…")))
    }))
  }

  createSnapshot(event) {
    const created = this.#take("ručne", this.snapshotNoteTarget.value)
    this.snapshotNoteTarget.value = ""
    this.update()
    this.#flashButton(event.currentTarget, created ? "✔ Snapshot uložený" : "Rovnaký ako posledný snapshot")
  }

  openSnapshot({ params: { id } }) {
    this.pending = this.#snapshot(id)
    const same = this.pending.content === this.box
    this.snapshotLabelTarget.textContent = this.#label(this.pending)
    this.#renderDiff(this.snapshotDiffTarget, this.box, this.pending.content, "Snapshot je rovnaký ako aktuálny prompt.")
    this.revertNoticeTarget.hidden = same || !this.#hasUnsavedEdits()
    this.restoreButtonTarget.disabled = same
    if (this.hasPublishSnapshotButtonTarget) this.publishSnapshotButtonTarget.hidden = this.pending.id === this.publishedId
    this.snapshotDialogTarget.showModal()
  }

  restoreSnapshot() {
    this.#restore(this.pending)
    this.snapshotDialogTarget.close()
    this.snapshotsDialogTarget.close()
  }

  #restore(snapshot) {
    if (this.#hasUnsavedEdits()) this.#take("pred obnovením snapshotu")
    this.promptTarget.value = snapshot.content
    this.baselineId = snapshot.id
    this.update()
  }

  // --- load the published version

  reset() {
    if (this.#changed()) this.resetDialogTarget.showModal()
    else this.confirmReset()
  }

  confirmReset() {
    this.resetDialogTarget.close()
    this.promptTarget.value = this.published.content
    this.baselineId = this.publishedId
    this.update()
  }

  snapshotAndReset() {
    this.#take("pred načítaním publikovanej verzie")
    this.confirmReset()
  }

  // --- diffs

  openDiff() {
    this.diffTitleTarget.textContent = "Rozdiel oproti publikovanej verzii"
    this.diffLegendTarget.replaceChildren(h("span", { class: "diff-del" }, "− publikovaná verzia"), " ", h("span", { class: "diff-add" }, "+ prompt v poli"))
    this.#renderDiff(this.diffTarget, this.published.content, this.box, "Prompt je rovnaký ako publikovaná verzia.")
    this.diffDialogTarget.showModal()
  }

  diffWithBaseline() {
    this.diffTitleTarget.textContent = `Rozdiel oproti snapshotu ${this.#label(this.baseline)}`
    this.diffLegendTarget.replaceChildren(h("span", { class: "diff-del" }, "− snapshot"), " ", h("span", { class: "diff-add" }, "+ prompt v poli"))
    this.#renderDiff(this.diffTarget, this.baseline.content, this.box, "Prompt je rovnaký ako snapshot.")
    this.diffDialogTarget.showModal()
  }

  copy(event) {
    this.#flashButton(event.currentTarget, "✔ Skopírované")
  }

  // --- publishing

  openPublish() {
    // C2: a box with no changes since its snapshot is that snapshot
    this.pub = this.publishesSavedSnapshot && !this.#unsaved() ? { source: "snapshot", id: this.baselineId } : { source: "box" }
    this.publishNoteTarget.value = ""
    this.#renderPublish()
    this.publishDialogTarget.showModal()
  }

  // C: from the snapshots list or the snapshot dialog; D: from the versions dialog
  publishSnapshot({ params: { id } }) {
    this.pub = { source: "snapshot", id: Number(id ?? this.pending.id) }
    this.publishNoteTarget.value = ""
    this.#renderPublish()
    this.publishDialogTarget.showModal()
  }

  // C: the radios and the select in the publish dialog
  pickSource() {
    const source = this.publishSourceTargets.find(radio => radio.checked).value
    this.pub = source === "box" ? { source } : { source, id: Number(this.publishSelectTarget.value) }
    this.#renderPublish()
  }

  pickSnapshot() {
    this.publishSourceTargets.find(radio => radio.value === "snapshot").checked = true
    this.pickSource()
  }

  // What publishing does now: { content, snapshot (the one published) or null (one is created), info, button, note, disabled }
  #publishPlan() {
    const variant = this.variantValue
    const note = this.publishNoteTarget.value.trim()

    if (this.pub.source === "snapshot") {
      const snapshot = this.#snapshot(this.pub.id)
      return {
        content: snapshot.content, snapshot, note: false, button: "Publikovať snapshot",
        info: `Produkcia začne posielať snapshot ${this.#label(snapshot)} (${[snapshot.reason, snapshot.author].filter(Boolean).join(" · ")}). ` +
          (snapshot.content === this.box ? "Je v ňom uložený prompt v poli." : "Prompt v poli sa nezmení."),
        disabled: snapshot.id === this.publishedId
      }
    }

    if (variant === "b" || variant === "d") {
      if (!this.#unsaved()) {
        return {
          content: this.box, snapshot: this.baseline, note: false, button: "Publikovať snapshot",
          info: `Prompt v poli je uložený v snapshote ${this.#label(this.baseline)}. Publikuje sa tento snapshot, nový sa nevytvorí.`,
          disabled: this.baselineId === this.publishedId
        }
      }
      return {
        content: this.box, snapshot: null, note: "required", button: "Uložiť snapshot a publikovať",
        info: "Prompt v poli sa uloží ako nový snapshot s poznámkou nižšie a produkcia ho začne hneď posielať.",
        disabled: !this.#changed() || note === ""
      }
    }

    const latest = this.snapshots[0]
    return {
      content: this.box, snapshot: latest.content === this.box ? latest : null, note: "optional", button: "Publikovať",
      info: this.publishesSavedSnapshot
        ? "Prompt v poli sa uloží ako nový snapshot a produkcia ho začne hneď posielať."
        : "Produkcia začne posielať prompt z poľa hneď po publikovaní.",
      disabled: !this.#changed()
    }
  }

  updatePublish() {
    this.#renderPublish()
  }

  #renderPublish() {
    const plan = this.#publishPlan()

    if (this.canPublishSnapshots) {
      for (const radio of this.publishSourceTargets) radio.checked = radio.value === this.pub.source
      this.publishSelectTarget.replaceChildren(...this.snapshots.filter(snapshot => snapshot.id !== this.publishedId).map(snapshot =>
        h("option", { value: snapshot.id, selected: snapshot.id === this.pub.id }, `${this.#label(snapshot)} · ${[snapshot.reason, snapshot.author].filter(Boolean).join(" · ")}`)))
    }
    if (this.hasPublishBoxLabelTarget) {
      const saved = !this.#unsaved()
      this.publishSourceTargets.find(radio => radio.value === "box").disabled = saved
      this.publishBoxLabelTarget.textContent = saved
        ? ` – je uložený v snapshote ${this.#label(this.baseline)}, publikuje sa ten`
        : " – neuložené zmeny, uloží sa ako nový snapshot"
    }
    this.publishInfoTarget.textContent = plan.info
    this.publishLegendTarget.textContent = this.pub.source === "snapshot" ? "+ snapshot" : "+ prompt v poli"
    this.#renderDiff(this.publishDiffTarget, this.published.content, plan.content, "Prompt je rovnaký ako publikovaná verzia.")
    this.publishNoteTarget.hidden = !plan.note
    this.publishNoteTarget.placeholder = plan.note === "required" ? "Čo sa zmenilo (povinné)" : "Poznámka (nepovinné)"
    this.publishButtonTarget.replaceChildren(icon("upload"), plan.button)
    this.publishButtonTarget.disabled = plan.disabled
  }

  publish() {
    const plan = this.#publishPlan()
    if (plan.disabled) return

    let snapshot = plan.snapshot
    if (!snapshot) {
      snapshot = { id: this.nextId++, time: this.#now(), reason: "pri publikovaní", author: ME, note: this.publishNoteTarget.value.trim(), content: plan.content }
      this.snapshots.unshift(snapshot)
    }
    snapshot.publishedAt = this.#now()
    snapshot.publishedBy = ME
    this.publishedId = snapshot.id
    if (this.pub.source === "box") this.baselineId = snapshot.id

    for (const name of ["publishDialog", "snapshotDialog", "snapshotsDialog"]) {
      const dialog = this[`has${name[0].toUpperCase()}${name.slice(1)}Target`] && this[`${name}Target`]
      if (dialog?.open) dialog.close()
    }
    this.update()
    this.#flash("Prompt je publikovaný, produkcia ho posiela od teraz.")
  }

  // --- D: versions

  openVersions() {
    this.selected = "box"
    this.#renderVersions()
    this.versionsDialogTarget.showModal()
  }

  selectVersion({ params: { key } }) {
    this.selected = key
    this.#renderVersions()
  }

  #renderVersions() {
    const unsaved = this.#unsaved()
    const row = (key, title, badges, hint) =>
      h("li", {}, h("button", { type: "button", class: "version", "aria-current": String(this.selected) === String(key) ? "true" : null,
        data: { action: "playground#selectVersion", playgroundKeyParam: key } },
      h("span", { class: "version-title" }, h("strong", {}, title), ...badges), h("span", { class: "hint" }, hint)))

    this.versionListTarget.replaceChildren(
      row("box", "Prompt v poli",
        [unsaved ? h("span", { class: "badge badge-unsaved" }, "neuložené zmeny") : h("span", { class: "badge badge-saved" }, "uložený")],
        unsaved ? `od snapshotu ${this.#label(this.baseline)}` : `rovnaký ako snapshot ${this.#label(this.baseline)}`),
      ...this.snapshots.map(snapshot => row(snapshot.id, this.#label(snapshot),
        [snapshot.id === this.publishedId && h("span", { class: "badge badge-live" }, "Publikovaná"),
          snapshot.id === this.baselineId && h("span", { class: "badge badge-base" }, "Východisko")],
        this.#meta(snapshot)))
    )

    const diff = h("pre", { class: "diff" })
    if (this.selected === "box") {
      this.#renderDiff(diff, this.baseline.content, this.box, "Prompt je rovnaký ako snapshot, z ktorého vychádza.")
      this.versionDetailTarget.replaceChildren(
        h("h3", {}, "Prompt v poli"),
        h("p", { class: "hint" }, unsaved ? "Zmeny od snapshotu, z ktorého vychádza:" : "Je uložený v snapshote, z ktorého vychádza."),
        h("p", { class: "hint" }, h("span", { class: "diff-del" }, `− snapshot ${this.#label(this.baseline)}`), " ", h("span", { class: "diff-add" }, "+ prompt v poli")),
        diff,
        h("div", { class: "version-actions" },
          unsaved && h("input", { type: "text", placeholder: "Poznámka (nepovinné)", "aria-label": "Poznámka k snapshotu", data: { playgroundTarget: "snapshotNote" } }),
          unsaved && h("button", { type: "button", data: { action: "playground#createSnapshot" } }, icon("save"), "Uložiť snapshot"),
          h("button", { type: "button", class: "primary", disabled: !this.#changed(), data: { action: "playground#openPublish" } }, icon("upload"), "Publikovať…")))
      return
    }

    const snapshot = this.#snapshot(this.selected)
    const same = snapshot.content === this.box
    this.#renderDiff(diff, this.box, snapshot.content, "Snapshot je rovnaký ako prompt v poli.")
    this.versionDetailTarget.replaceChildren(
      h("h3", {}, `Snapshot ${this.#label(snapshot)}`),
      h("p", { class: "hint" }, this.#meta(snapshot), snapshot.publishedAt && ` · publikovaná ${snapshot.publishedAt}`),
      h("p", { class: "hint" }, h("span", { class: "diff-del" }, "− prompt v poli"), " ", h("span", { class: "diff-add" }, "+ snapshot")),
      diff,
      !same && this.#hasUnsavedEdits() ? h("p", { class: "hint" }, "Prompt v poli sa pred obnovením uloží ako snapshot.") : "",
      h("div", { class: "version-actions" },
        h("button", { type: "button", disabled: same, data: { action: "playground#restoreVersion" } }, icon("rotate-ccw"), "Obnoviť do poľa"),
        snapshot.id !== this.publishedId &&
          h("button", { type: "button", class: "primary", data: { action: "playground#publishSnapshot", playgroundIdParam: snapshot.id } }, icon("upload"), "Publikovať…")))
  }

  restoreVersion() {
    this.#restore(this.#snapshot(this.selected))
    this.selected = "box"
    this.#renderVersions()
  }

  // --- helpers

  #flash(message) {
    this.flashTarget.textContent = message
    this.flashTarget.hidden = false
    clearTimeout(this.flashTimer)
    this.flashTimer = setTimeout(() => { this.flashTarget.hidden = true }, 4000)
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

// The app's line diff (prompt_playground_controller.js #diffLines).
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
