import {Controller} from "@hotwired/stimulus"

// The dialog that maps a municipality boundary to a municipality, a district boundary to a city part
// (admin/municipality_boundaries/edit): it says what changes and the admin confirms it.
// Connects to data-controller="boundary-mapping"
export default class extends Controller {
    static targets = ["dialog", "summary", "submit", "returnTo"]

    open() {
        this.dialogTarget.showModal();
    }

    close() {
        this.dialogTarget.close();
    }

    // the dialog closes by itself, the map must not see the key, it would unselect the boundary
    closeOnEscape(event) {
        event.stopPropagation();
    }

    pick(event) {
        const radio = event.target;
        if (radio.name !== 'target') return;

        const changed = !radio.defaultChecked;
        this.summaryTarget.textContent = changed
            ? `Hranica bude ${radio.value ? `spárovaná: ${radio.dataset.label}` : 'nespárovaná'}.`
            : 'Hranica je už takto spárovaná.';
        this.submitTarget.disabled = !changed;
    }

    // back to the map with its filter
    submit() {
        this.returnToTarget.value = window.location.href;
    }
}
