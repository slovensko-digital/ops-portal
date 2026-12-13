import {Controller} from "@hotwired/stimulus"

// The dialog that maps a boundary to a municipality or a city part (admin/municipality_boundaries/edit): it says what
// changes and the admin confirms it.
// Connects to data-controller="boundary-mapping"
export default class extends Controller {
    static targets = ["dialog", "summary", "submit", "returnTo"]
    static values = {kind: String}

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
        const kindChange = radio.dataset.kind && radio.dataset.kind !== this.kindValue
            ? ` Hranica bude ${radio.dataset.kind === 'district' ? 'hranicou mestskej časti' : 'hranicou obce'}.`
            : '';
        this.summaryTarget.textContent = changed
            ? `Hranica bude ${radio.value ? `spárovaná: ${radio.dataset.label}` : 'nespárovaná'}.${kindChange}`
            : 'Hranica je už takto spárovaná.';
        this.submitTarget.disabled = !changed;
    }

    // back to the map with its filter
    submit() {
        this.returnToTarget.value = window.location.href;
    }
}
