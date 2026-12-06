import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
    static targets = ["button", "status"]
    static values = { url: String }

    locate() {
        if (!navigator.geolocation) {
            this.statusTarget.textContent = "Váš prehliadač nepodporuje zistenie polohy."
            return
        }

        this.buttonTarget.disabled = true
        this.statusTarget.textContent = "Zisťujeme vašu polohu…"
        navigator.geolocation.getCurrentPosition(
            ({ coords }) => {
                if (!this.element.isConnected) return
                const url = new URL(this.urlValue, window.location.origin)
                url.searchParams.set("na_overenie", `${coords.latitude},${coords.longitude}`)
                this.buttonTarget.disabled = false
                this.statusTarget.textContent = ""
                Turbo.visit(url.toString())
            },
            () => {
                if (!this.element.isConnected) return
                this.buttonTarget.disabled = false
                this.statusTarget.textContent = "Polohu sa nepodarilo zistiť. Skontrolujte povolenia a skúste znova."
            },
            { timeout: 10000, maximumAge: 0 }
        )
    }
}
