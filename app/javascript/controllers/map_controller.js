import { Controller } from "@hotwired/stimulus"
import * as L from "leaflet"

// Renders an activity route on an OpenStreetMap (Leaflet) map. The route is a
// GeoJSON FeatureCollection; when shade data is present each segment carries a
// `classification` property and is colored accordingly.
const SHADE_COLORS = {
  sun: "#f59e0b",
  shaded: "#3b82f6",
  tree: "#16a34a",
  night: "#6366f1",
  unknown: "#9ca3af"
}

export default class extends Controller {
  static values = {
    tileUrl: String,
    attribution: String,
    maxZoom: { type: Number, default: 19 },
    fallbackColor: { type: String, default: "#2563eb" },
    hiddenColor: { type: String, default: "#ef4444" },
    geojson: Object,
    hiddenGeojson: Object
  }

  connect() {
    this.map = L.map(this.element, { scrollWheelZoom: false, attributionControl: true })

    L.tileLayer(this.tileUrlValue, {
      attribution: this.attributionValue,
      maxZoom: this.maxZoomValue
    }).addTo(this.map)

    const route = L.geoJSON(this.geojsonValue, {
      style: (feature) => {
        const klass = feature.properties && feature.properties.classification
        return {
          color: SHADE_COLORS[klass] || this.fallbackColorValue,
          weight: 4,
          opacity: 0.9
        }
      }
    }).addTo(this.map)

    // Overlay marking the start/end the owner has chosen to hide on shared
    // links — a dashed line on top of the base route so they can see exactly
    // what a viewer won't.
    if (this.hasHiddenGeojsonValue && Object.keys(this.hiddenGeojsonValue).length > 0) {
      L.geoJSON(this.hiddenGeojsonValue, {
        interactive: false,
        style: {
          color: this.hiddenColorValue,
          weight: 5,
          opacity: 0.85,
          dashArray: "3 7",
          lineCap: "round"
        }
      }).addTo(this.map)
    }

    try {
      this.map.fitBounds(route.getBounds(), { padding: [24, 24] })
    } catch (_e) {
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
