import { Controller } from "@hotwired/stimulus"
import { Turbo } from "@hotwired/turbo-rails"

// The confirm modal of the admin (admin/_confirm, in the admin layout). It is Turbo's confirm method on admin
// pages, so a form or a link with data-turbo-confirm asks in it instead of the browser's confirm(). The
// confirm button says data-confirm-button of the form, of its submit button or of the element given, else
// "Potvrdiť". A controller asks with Turbo.config.forms.confirm(message, element) too, it resolves to true
// when the admin confirms.
export default class extends Controller {
  static targets = ["message", "button"]

  connect() {
    this.previous = Turbo.config.forms.confirm
    Turbo.config.forms.confirm = (message, element, submitter) => this.ask(message, submitter ?? element)
  }

  disconnect() {
    Turbo.config.forms.confirm = this.previous
  }

  // The confirm button is a <form method="dialog"> button with value="confirm": closing, the dialog keeps its value.
  ask(message, element) {
    this.messageTarget.textContent = message
    this.buttonTarget.textContent = element?.closest("[data-confirm-button]")?.dataset.confirmButton ?? "Potvrdiť"
    this.element.returnValue = ""
    this.element.showModal()

    return new Promise(resolve => {
      this.element.addEventListener("close", () => resolve(this.element.returnValue === "confirm"), { once: true })
    })
  }
}
