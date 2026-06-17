import { Controller } from "@hotwired/stimulus"
import * as L from "leaflet"

// Animated terrain-shadow overlay for an activity's route, following shady.run's
// official map guide (https://shady.run/docs/map-guide). The route is drawn
// colored by shade classification; underneath it, a raster painted from the
// `shadow_grid` (per-cell terrain horizon angles) shows where terrain shadow
// falls for the sun's position at a given time. A day scrubber sweeps the sun so
// the shadows move; playback starts at the route's own start time.
const PLAYBACK_SECONDS = 24 // sweep a full day in ~this many seconds
const MINUTES_PER_DAY = 1440

export default class extends Controller {
  static targets = ["map", "toggle", "scrubber", "clock"]
  static values = {
    tileUrl: String,
    attribution: String,
    maxZoom: { type: Number, default: 19 },
    fallbackColor: { type: String, default: "#2563eb" },
    hiddenColor: { type: String, default: "#ef4444" },
    geojson: Object,
    hiddenGeojson: Object,
    colors: Object,
    gridUrl: String,
    coords: Array, // route points [[lat, lng], ...] for the runner dot
    timeS: Array, // cumulative seconds at each point, aligned to coords
    dayStartMs: Number, // local midnight of the route's date, as a UTC epoch (ms)
    startMinute: Number, // route start, as minute-of-day in local time
    tzOffsetMinutes: { type: Number, default: 0 }
  }

  connect() {
    this.minute = this.hasStartMinuteValue ? this.startMinuteValue : 12 * 60
    this.coords = this.coordsValue
    this.timeS = this.timeSValue
    this.playing = false
    this.buildMap()
    this.loadGrid()
  }

  disconnect() {
    this.stop()
    if (this.map) { this.map.remove(); this.map = null }
  }

  buildMap() {
    this.map = L.map(this.mapTarget, { scrollWheelZoom: false })
    L.tileLayer(this.tileUrlValue, { attribution: this.attributionValue, maxZoom: this.maxZoomValue }).addTo(this.map)

    // A dedicated pane below the route vectors so the shadow raster sits under
    // the route line, not over it.
    this.map.createPane("shadow")
    this.map.getPane("shadow").style.zIndex = 250

    const route = L.geoJSON(this.geojsonValue, {
      style: (feature) => ({
        color: this.colorsValue[feature.properties && feature.properties.classification] || this.fallbackColorValue,
        weight: 4,
        opacity: 0.95
      })
    }).addTo(this.map)

    if (this.hasHiddenGeojsonValue && Object.keys(this.hiddenGeojsonValue).length > 0) {
      L.geoJSON(this.hiddenGeojsonValue, {
        interactive: false,
        style: { color: this.hiddenColorValue, weight: 5, opacity: 0.85, dashArray: "3 7", lineCap: "round" }
      }).addTo(this.map)
    }

    try {
      this.map.fitBounds(route.getBounds(), { padding: [24, 24] })
    } catch (_e) {
      this.map.setView([0, 0], 2)
    }
  }

  async loadGrid() {
    try {
      this.grid = await (await fetch(this.gridUrlValue)).json()
    } catch (_e) {
      return // no grid → route-only map, controls stay inert
    }
    const [w, s, e, n] = this.grid.bounds
    this.gridBounds = [[s, w], [n, e]]
    this.centerLat = (s + n) / 2
    this.centerLng = (w + e) / 2
    this.binW = 360 / this.grid.n_azimuths
    this.canvas = Object.assign(document.createElement("canvas"), { width: this.grid.nx, height: this.grid.ny })
    this.ctx = this.canvas.getContext("2d")

    this.render()
  }

  // ── controls ──────────────────────────────────────────────────────

  toggle() {
    this.playing ? this.stop() : this.play()
  }

  play() {
    if (!this.grid) return
    this.playing = true
    if (this.hasToggleTarget) this.toggleTarget.textContent = "Pause"
    this._last = null
    if (this._raf) cancelAnimationFrame(this._raf)
    this._raf = requestAnimationFrame(this.tick.bind(this))
  }

  stop() {
    this.playing = false
    if (this.hasToggleTarget) this.toggleTarget.textContent = "Play"
    if (this._raf) { cancelAnimationFrame(this._raf); this._raf = null }
  }

  tick(now) {
    if (!this.playing) return
    if (this._last != null) {
      this.minute += ((now - this._last) / 1000) * (MINUTES_PER_DAY / PLAYBACK_SECONDS)
      if (this.minute >= MINUTES_PER_DAY) this.minute -= MINUTES_PER_DAY
    }
    this._last = now
    this.render()
    this._raf = requestAnimationFrame(this.tick.bind(this))
  }

  scrub() {
    if (!this.hasScrubberTarget) return
    this.stop()
    this.minute = (Number(this.scrubberTarget.value) / 1000) * MINUTES_PER_DAY
    this.render()
  }

  // ── rendering ─────────────────────────────────────────────────────

  render() {
    if (!this.grid) return
    const when = new Date(this.dayStartMsValue + this.minute * 60000)
    const sun = sunPosition(when, this.centerLat, this.centerLng)
    this.paintShadow(sun)
    this.positionMarker()

    if (this.hasScrubberTarget && document.activeElement !== this.scrubberTarget) {
      this.scrubberTarget.value = Math.round((this.minute / MINUTES_PER_DAY) * 1000)
    }
    if (this.hasClockTarget) this.clockTarget.textContent = formatClock(this.minute)
  }

  // The runner's dot, tracking the day clock: it sits at the start until the run
  // begins, advances along the route during the run, and rests at the finish
  // afterward — so it only moves during the minutes the run actually happened.
  positionMarker() {
    if (!this.coords || this.coords.length < 2) return
    const elapsed = this.timeS[this.timeS.length - 1] || 0
    const sec = Math.max(0, Math.min(elapsed, (this.minute - this.startMinuteValue) * 60))
    const i = bisect(this.timeS, sec)
    const j = Math.min(i + 1, this.coords.length - 1)
    const span = this.timeS[j] - this.timeS[i]
    const f = span > 0 ? (sec - this.timeS[i]) / span : 0
    const lat = this.coords[i][0] + (this.coords[j][0] - this.coords[i][0]) * f
    const lng = this.coords[i][1] + (this.coords[j][1] - this.coords[i][1]) * f
    if (this.marker) {
      this.marker.setLatLng([lat, lng])
    } else {
      this.marker = L.circleMarker([lat, lng], {
        radius: 6, weight: 2, color: "#fff", fillColor: "#111827", fillOpacity: 1, pane: "markerPane"
      }).addTo(this.map)
    }
  }

  // shady.run map guide: a cell is shaded when the sun is below its interpolated
  // terrain horizon (or below the actual horizon). Paint shaded cells into the
  // grid-sized canvas and (re)place it as an image overlay. Cells are row-major
  // from the NW corner, so the canvas maps straight onto [[s,w],[n,e]].
  paintShadow(sun) {
    const g = this.grid
    const img = this.ctx.createImageData(g.nx, g.ny)
    const a = (((sun.azimuth % 360) + 360) % 360) / this.binW
    const i0 = Math.floor(a) % g.n_azimuths
    const i1 = (i0 + 1) % g.n_azimuths
    const f = a - Math.floor(a)
    for (let r = 0; r < g.ny; r++) {
      for (let c = 0; c < g.nx; c++) {
        const cell = g.horizons[r * g.nx + c]
        const horizon = cell[i0] * (1 - f) + cell[i1] * f
        if (sun.altitude <= 0 || sun.altitude < horizon) {
          const p = (r * g.nx + c) * 4
          img.data[p] = 32; img.data[p + 1] = 58; img.data[p + 2] = 110; img.data[p + 3] = 120
        }
      }
    }
    this.ctx.putImageData(img, 0, 0)
    const url = this.canvas.toDataURL()
    if (this.overlay) {
      this.overlay.setUrl(url)
    } else {
      this.overlay = L.imageOverlay(url, this.gridBounds, { opacity: 0.9, interactive: false, pane: "shadow" }).addTo(this.map)
    }
  }
}

// Sun altitude + azimuth (degrees, azimuth from North clockwise) for a UTC
// instant — a compact NOAA approximation, validated to ~0.1° against shady.run.
function sunPosition(date, lat, lng) {
  const rad = Math.PI / 180
  const n = date.getTime() / 86400000 + 2440587.5 - 2451545.0
  const L = (((280.460 + 0.9856474 * n) % 360) + 360) % 360
  const g = (((357.528 + 0.9856003 * n) % 360) + 360) % 360
  const lambda = L + 1.915 * Math.sin(g * rad) + 0.020 * Math.sin(2 * g * rad)
  const eps = 23.439 - 0.0000004 * n
  const alpha = Math.atan2(Math.cos(eps * rad) * Math.sin(lambda * rad), Math.cos(lambda * rad)) / rad
  const delta = Math.asin(Math.sin(eps * rad) * Math.sin(lambda * rad)) / rad
  const gmst = (((280.46061837 + 360.98564736629 * n) % 360) + 360) % 360
  const H = (((gmst + lng - alpha) % 360) + 540) % 360 - 180
  const latR = lat * rad, dR = delta * rad, HR = H * rad
  const altitude = Math.asin(Math.sin(latR) * Math.sin(dR) + Math.cos(latR) * Math.cos(dR) * Math.cos(HR)) / rad
  let azimuth = Math.atan2(-Math.sin(HR), Math.tan(dR) * Math.cos(latR) - Math.sin(latR) * Math.cos(HR)) / rad
  return { altitude, azimuth: (azimuth + 360) % 360 }
}

// Largest index whose value is <= target (binary search; values are monotonic).
function bisect(values, target) {
  let lo = 0
  let hi = values.length - 1
  if (target <= values[0]) return 0
  if (target >= values[hi]) return hi
  while (lo < hi) {
    const mid = (lo + hi + 1) >> 1
    if (values[mid] <= target) lo = mid
    else hi = mid - 1
  }
  return lo
}

function formatClock(minuteOfDay) {
  const m = ((Math.round(minuteOfDay) % MINUTES_PER_DAY) + MINUTES_PER_DAY) % MINUTES_PER_DAY
  const h = Math.floor(m / 60)
  return `${String(h).padStart(2, "0")}:${String(m % 60).padStart(2, "0")}`
}
