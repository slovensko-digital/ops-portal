import {Controller} from "@hotwired/stimulus"
import L from 'leaflet';

const SLOVAKIA_BOUNDS = [[47.483, 15.781], [50.032, 22.813]];
// Nominatim does not allow searching on every key press, the name is searched once the admin stops typing
const SUGGEST_DELAY = 600;
const SUGGEST_MIN_LENGTH = 3;
const PICKED_STYLE = {radius: 8, color: '#ff4761', fillColor: '#ff4761', fillOpacity: .5};
const SUGGESTED_STYLE = {radius: 7, color: '#555', fillColor: '#888', fillOpacity: .5};

// The admin picks the location of a new municipality: the name typed in the form suggests municipalities of that name
// on OpenStreetMap, in a list and on the map, and the picked one gives its center. A click on the map picks any place.
// Connects to data-controller="municipality-location"
export default class extends Controller {
    static targets = ["map", "latitude", "longitude", "query", "suggest", "suggestions", "status", "results"]
    static values = {searchUrl: String}

    connect() {
        // Leaflet drops a view asked for while it animates a zoom, so a suggestion picked right after the map zoomed to
        // all of them would not be centered
        this.map = L.map(this.mapTarget, {maxZoom: 19, zoomAnimation: false});
        L.tileLayer('https://a.tile.openstreetmap.org/{z}/{x}/{y}.png', {
            attribution: '© OpenStreetMap',
            maxNativeZoom: 18,
            maxZoom: 19,
        }).addTo(this.map);
        this.suggestions = L.layerGroup().addTo(this.map);

        // the form re-rendered with errors keeps the picked location
        const latitude = parseFloat(this.latitudeTarget.value);
        const longitude = parseFloat(this.longitudeTarget.value);
        if (isNaN(latitude) || isNaN(longitude)) {
            this.map.fitBounds(SLOVAKIA_BOUNDS);
        } else {
            this.place([latitude, longitude]);
            this.pickedView = {center: L.latLng(latitude, longitude), zoom: 13};
            this.restorePickedView();
        }

        this.map.on('click', event => {
            this.pick(event.latlng);
            // a click does not move the map
            this.pickedView = {center: this.map.getCenter(), zoom: this.map.getZoom()};
        });
    }

    disconnect() {
        clearTimeout(this.suggestTimeout);
        this.abortController?.abort();
        this.map.remove();
    }

    suggest() {
        clearTimeout(this.suggestTimeout);
        this.abortController?.abort();

        const query = this.queryTarget.value.trim();
        if (query.length < SUGGEST_MIN_LENGTH) {
            this.clearSuggestions();
            this.showStatus(null);
            return;
        }

        this.suggestTimeout = setTimeout(() => this.search(query), SUGGEST_DELAY);
    }

    // the name field focused again shows the suggestions for its name, searched again only when it changed
    reopen() {
        const query = this.queryTarget.value.trim();
        if (query.length < SUGGEST_MIN_LENGTH) return;

        if (query === this.lastQuery) {
            this.showSuggestions(this.lastPlaces);
        } else {
            this.search(query);
        }
    }

    // Closed without a pick, the map shows the picked location again, as the suggestions moved it. With no location
    // picked yet the suggested points stay, the admin may still pick one on the map.
    close() {
        clearTimeout(this.suggestTimeout);
        this.abortController?.abort();
        this.showStatus(null);
        if (this.pickedView) {
            this.clearSuggestions();
            this.restorePickedView();
        } else {
            this.hideList();
        }
    }

    closeOutside(event) {
        if (!this.suggestTarget.contains(event.target)) this.close();
    }

    async search(query) {
        this.abortController = new AbortController();
        this.showStatus('Hľadám obce s týmto názvom…');

        let places;
        try {
            const url = `${this.searchUrlValue}?${new URLSearchParams({query})}`;
            const response = await fetch(url, {headers: {Accept: 'application/json'}, signal: this.abortController.signal});
            if (!response.ok) throw new Error(response.statusText);
            places = await response.json();
        } catch (error) {
            if (error.name === 'AbortError') return;
            this.clearSuggestions();
            this.showStatus('Hľadanie obce na mape zlyhalo, kliknite na mape na jej stred.');
            return;
        }

        this.lastQuery = query;
        this.lastPlaces = places;
        this.showStatus(null);
        this.showSuggestions(places);
    }

    showSuggestions(places) {
        if (places.length === 0) {
            this.clearSuggestions();
            this.showStatus('Na mape sa nenašla obec s týmto názvom, kliknite na mape na jej stred.');
            return;
        }

        this.suggestions.clearLayers();
        places.forEach(place => {
            L.circleMarker([place.latitude, place.longitude], SUGGESTED_STYLE)
                .bindTooltip(place.name)
                .on('click', event => {
                    L.DomEvent.stopPropagation(event);
                    this.choose(place);
                })
                .addTo(this.suggestions);
        });
        this.map.fitBounds(places.map(place => [place.latitude, place.longitude]), {padding: [40, 40], maxZoom: 12});

        this.resultsTarget.replaceChildren(...places.map(place => {
            const button = document.createElement('button');
            button.type = 'button';
            button.textContent = place.name;
            button.addEventListener('click', () => this.choose(place));
            const item = document.createElement('li');
            item.append(button);
            return item;
        }));
        this.resultsTarget.hidden = false;
        this.toggleSuggestions();
    }

    hideList() {
        this.resultsTarget.hidden = true;
        this.toggleSuggestions();
    }

    clearSuggestions() {
        this.suggestions.clearLayers();
        this.resultsTarget.replaceChildren();
        this.hideList();
    }

    toggleSuggestions() {
        this.suggestionsTarget.hidden = this.statusTarget.hidden && this.resultsTarget.hidden;
    }

    choose(place) {
        const center = L.latLng(place.latitude, place.longitude);
        this.clearSuggestions();
        this.pick(center);
        this.pickedView = {bounds: this.boundsAround(center, place.bounds)};
        this.restorePickedView();
    }

    restorePickedView() {
        const {bounds, center, zoom} = this.pickedView;
        if (bounds) {
            this.map.fitBounds(bounds);
        } else {
            this.map.setView(center, zoom);
        }
    }

    // The bounds mirrored around the center, so the map shows the whole municipality with its center in the middle:
    // the center is its admin centre, often off the middle of its bounds.
    boundsAround(center, bounds) {
        const [[south, west], [north, east]] = bounds;
        return L.latLngBounds(bounds).extend([
            [2 * center.lat - south, 2 * center.lng - west],
            [2 * center.lat - north, 2 * center.lng - east],
        ]);
    }

    showStatus(text) {
        this.statusTarget.textContent = text || '';
        this.statusTarget.hidden = !text;
        this.toggleSuggestions();
    }

    pick(latlng) {
        this.place(latlng);
        this.latitudeTarget.value = latlng.lat.toFixed(7);
        this.longitudeTarget.value = latlng.lng.toFixed(7);
    }

    place(latlng) {
        if (this.marker) {
            this.marker.setLatLng(latlng);
            return;
        }

        this.marker = L.circleMarker(latlng, PICKED_STYLE).addTo(this.map);
    }
}
