import { Controller } from "@hotwired/stimulus"
import L from "leaflet"

export default class extends Controller {
    static targets = ["button", "status", "map", "confirm"]
    static values = { url: String }

    chooseLocation() {
        this.mapTarget.hidden = false
        this.confirmTarget.hidden = false
        if (this.map) return

        this.map = L.map(this.mapTarget).fitBounds([[47.483, 15.781], [50.032, 22.813]])
        L.tileLayer("https://tile.openstreetmap.org/{z}/{x}/{y}.png", {
            attribution: "© OpenStreetMap", maxZoom: 19
        }).addTo(this.map)
        this.map.on("click", ({ latlng }) => {
            this.selectedLocation = latlng
            if (this.selection) this.selection.remove()
            this.selection = L.circle(latlng, { radius: 500 }).addTo(this.map)
            this.confirmTarget.disabled = false
            this.statusTarget.textContent = "Poloha je vybraná. Potvrďte vyhľadávanie."
        })
        this.statusTarget.textContent = "Priblížte mapu a kliknite na požadované miesto."
    }

    confirmLocation() {
        if (!this.selectedLocation) return
        const { lat, lng } = this.selectedLocation
        const url = new URL(this.urlValue, window.location.origin)
        url.searchParams.set("na_overenie", `${lat},${lng}`)
        Turbo.visit(url.toString())
    }

    disconnect() {
        this.map?.remove()
        this.map = null
        this.selection = null
        this.selectedLocation = null
        this.confirmTarget.disabled = true
        this.confirmTarget.hidden = true
        this.mapTarget.hidden = true
    }

    locate() {
        if (!navigator.geolocation) {
            this.statusTarget.textContent = "Váš prehliadač nepodporuje zistenie polohy. Vyberte polohu na mape."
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
                this.statusTarget.textContent = "Polohu sa nepodarilo zistiť. Skontrolujte povolenia alebo vyberte polohu na mape."
            },
            { timeout: 10000, maximumAge: 0 }
        )
    }
}
