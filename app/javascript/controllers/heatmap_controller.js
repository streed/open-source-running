import { Controller } from "@hotwired/stimulus"
import * as L from "leaflet"

// Personal route heatmap: every activity is drawn as a low-opacity warm line on
// a shared Leaflet canvas. Where routes overlap, the translucent strokes
// composite, so roads you travel often build up into brighter, "hotter" lines —
// a self-hosted take on Strava's personal heatmap. Dependency-free: the additive
// canvas blending IS the heatmap (no separate heat-layer plugin).
export default class extends Controller {
  static values = {
    tileUrl: String,
    attribution: String,
    maxZoom: { type: Number, default: 19 },
    routes: Array,
    bounds: Array,
    color: { type: String, default: "#f97316" },
    weight: { type: Number, default: 2 },
    opacity: { type: Number, default: 0.45 }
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

    // One shared canvas so separate polylines composite into density. `padding`
    // keeps strokes drawn slightly beyond the viewport while panning.
    const renderer = L.canvas({ padding: 0.5 })
    const style = {
      renderer,
      color: this.colorValue,
      weight: this.weightValue,
      opacity: this.opacityValue,
      interactive: false,
      lineCap: "round",
      lineJoin: "round"
    }

    for (const line of this.routesValue) {
      if (line.length < 2) continue
      L.polyline(line, style).addTo(this.map)
    }

    const bounds = this.boundsValue
    if (bounds && bounds.length === 2) {
      this.map.fitBounds(bounds, { padding: [24, 24] })
    } else {
      this.map.setView([0, 0], 2)
    }
  }

  disconnect() {
    if (this.map) {
      this.map.remove()
      this.map = null
    }
  }
}
