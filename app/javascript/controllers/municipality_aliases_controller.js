import {Controller} from "@hotwired/stimulus"

// The aliases of a new municipality follow its name as its URL slug ("Vysoké Tatry" → "vysoke-tatry"), until the
// admin changes them.
// Connects to data-controller="municipality-aliases"
export default class extends Controller {
    static targets = ["name", "aliases"]

    connect() {
        // the form re-rendered with errors keeps following the name if its aliases still are its slug
        this.filled = this.slug(this.nameTarget.value);
    }

    // empty aliases, or the ones filled from the name, follow it; the admin's own stay
    fill() {
        const aliases = this.aliasesTarget.value.trim();
        if (aliases !== '' && aliases !== this.filled) return;

        this.filled = this.slug(this.nameTarget.value);
        this.aliasesTarget.value = this.filled;
    }

    slug(text) {
        return text.normalize('NFD').replace(/[̀-ͯ]/g, '').toLowerCase()
            .replace(/[^a-z0-9]+/g, '-').replace(/^-+|-+$/g, '');
    }
}
