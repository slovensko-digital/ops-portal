import {Controller} from "@hotwired/stimulus"
import L from 'leaflet';

// The location of a municipality on its admin page, the point the admin picked when creating it, or of a city part on
// its admin page, the point the district boundary import matches its boundary by.
// Connects to data-controller="municipality-point"
export default class extends Controller {
    static values = {latitude: Number, longitude: Number}

    connect() {
        const point = [this.latitudeValue, this.longitudeValue];
        this.map = L.map(this.element, {maxZoom: 19}).setView(point, 13);
        L.tileLayer('https://a.tile.openstreetmap.org/{z}/{x}/{y}.png', {
            attribution: '© OpenStreetMap',
            maxNativeZoom: 18,
            maxZoom: 19,
        }).addTo(this.map);
        L.circleMarker(point, {radius: 8, color: '#ff4761', fillColor: '#ff4761', fillOpacity: .5}).addTo(this.map);
    }

    disconnect() {
        this.map.remove();
    }
}
