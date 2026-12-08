import { Controller } from "@hotwired/stimulus";

export default class extends Controller {
  static targets = ["input", "scrollAnchor"]
  connect() {
    if( this.hasScrollAnchorTarget ) {
      this.scrollAnchorTarget.scrollIntoView({block: "center", behavior: "smooth"});
    }
    this.inputTarget.focus();
    this.moveCaretToEnd();
  }

  // focus() leaves the caret at the start of a filled input, e.g. after going back to a page from the cache.
  moveCaretToEnd() {
    if( this.inputTarget.selectionStart === null ) return;

    const end = this.inputTarget.value.length;
    this.inputTarget.setSelectionRange(end, end);
  }
}
