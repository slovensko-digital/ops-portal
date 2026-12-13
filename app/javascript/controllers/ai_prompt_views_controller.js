import { Controller } from "@hotwired/stimulus"
import { Marked } from "marked"

// HTML in the prompt is shown as text, the markdown view only shows how the text reads as markdown
const markdown = new Marked({ renderer: { html: ({ text }) => escapeHtml(text) } })

// The views of the prompt in the prompt playground, switched by the buttons above it: the text box, the
// text rendered as markdown, only to read, to see that it reads as intended, and for generatechecks the
// checks view (ai-prompt-checks). The page remembers the view of each prompt.
export default class extends Controller {
  static targets = ["button", "view", "text", "markdown"]
  static values = { storageKey: String, default: String }

  connect() {
    this.#show(localStorage.getItem(this.storageKeyValue))
  }

  show({ params: { view } }) {
    this.#show(view)
  }

  // After every change of the text: an edit, the draft put in the box.
  render() {
    if (this.markdownTarget.hidden) return

    this.markdownTarget.innerHTML = markdown.parse(this.textTarget.value)
  }

  #show(view) {
    if (!this.viewTargets.some(target => target.dataset.view === view)) view = this.defaultValue

    localStorage.setItem(this.storageKeyValue, view)
    for (const target of this.viewTargets) target.hidden = target.dataset.view !== view
    for (const button of this.buttonTargets) button.setAttribute("aria-pressed", button.dataset.aiPromptViewsViewParam === view)
    this.render()
  }
}

function escapeHtml(text) {
  const element = document.createElement("span")
  element.textContent = text
  return element.innerHTML
}
