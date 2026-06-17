import { Controller } from "@hotwired/stimulus"
import * as L from "leaflet"

// Map of activity start points: one clickable pin per activity. Clicking a pin
// opens a popup whose title links to that activity's page. Pins are vector
// circle markers (no marker-icon image assets needed, matching the app's
// dependency-free, self-hosted ethos) drawn on a shared canvas so the map stays
// fast even with a couple thousand of them.
export default class extends Controller {
  static values = {
    tileUrl: String,
    attribution: String,
    maxZoom: { type: Number, default: 19 },
    markers: Array,
    bounds: Array,
    color: { type: String, default: "#f97316" }
  }

  connect() {
    this.map = L.map(this.element, {
      preferCanvas: true,
      scrollWheelZoom: false,
      attributionControl: true
    })

    L.tileLayer(this.tileUrlValue, {
      attribution: this.attributionValue,
      maxZoom: this.maxZoomValue
    }).addTo(this.map)

    const style = {
      radius: 6,
      color: "#ffffff",
      weight: 2,
      fillColor: this.colorValue,
      fillOpacity: 0.9
    }

    for (const marker of this.markersValue) {
      L.circleMarker([marker.lat, marker.lng], style)
        .bindPopup(this.popup(marker))
        .addTo(this.map)
    }

    const bounds = this.boundsValue
    if (bounds && bounds.length === 2) {
      // maxZoom keeps a single pin (or a tight cluster) from zooming all the way in.
      this.map.fitBounds(bounds, { padding: [30, 30], maxZoom: 14 })
    } else {
      this.map.setView([0, 0], 2)
    }
  }

  // The activity title as a same-origin link to its page — Turbo handles the
  // navigation. Built as a DOM node (not an HTML string) so the title can't
  // break out of the markup.
  popup(marker) {
    const link = document.createElement("a")
    link.href = marker.url
    link.textContent = marker.title
    link.className = "font-semibold"
    return link
  }

  disconnect() {
    if (this.map) {
      this.map.remove()
      this.map = null
    }
  }
}
