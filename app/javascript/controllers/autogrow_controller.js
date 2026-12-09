import { Controller } from "@hotwired/stimulus"

// A textarea as high as its text and two more lines, so it never scrolls. It fits on connect, when
// its width changes (the window resized, shown after it was hidden) and on the fit action: input,
// and an event of the controller that sets its value from code.
//
// Shrinking it to measure the text would scroll the page or the panel it is in when that is
// scrolled to the bottom, so their scroll positions are kept.
export default class extends Controller {
  connect() {
    this.width = null
    this.observer = new ResizeObserver(() => {
      if (this.element.clientWidth === this.width) return
      this.width = this.element.clientWidth
      this.fit()
    })
    this.observer.observe(this.element)
  }

  disconnect() {
    this.observer.disconnect()
  }

  fit() {
    const textarea = this.element
    if (textarea.clientWidth === 0) return // hidden, it fits when shown

    const scrolled = this.#scrolledAncestors()
    const style = getComputedStyle(textarea)
    const borders = parseFloat(style.borderTopWidth) + parseFloat(style.borderBottomWidth)
    textarea.style.height = "auto"
    textarea.style.height = `${textarea.scrollHeight + borders + 2 * parseFloat(style.lineHeight)}px`
    for (const [element, scrollTop] of scrolled) element.scrollTop = scrollTop
  }

  #scrolledAncestors() {
    const scrolled = []
    for (let element = this.element.parentElement; element; element = element.parentElement) {
      if (element.scrollTop > 0) scrolled.push([element, element.scrollTop])
    }
    return scrolled
  }
}
