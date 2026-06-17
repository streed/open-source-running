import { Controller } from "@hotwired/stimulus"

// Hover interactivity for the server-rendered SVG charts: a crosshair + dot
// track the mouse along the plot and a readout shows the value + distance at the
// nearest point. Points are normalized fractions (0..1) so they line up with the
// rendered line regardless of size.
//
// Every chart on the activity page shares the same distance x-axis, so a hover
// over any one chart is broadcast on `window` and each chart draws a cursor at
// the same fraction. The crosshair sits at the broadcast fraction (identical
// across charts) while each chart's dot snaps to its own nearest point so it
// stays on its line, and each readout shows that chart's own value.
export default class extends Controller {
  static values = { points: Array }
  static targets = ["plot", "crosshair", "dot", "readout"]

  connect() {
    if (!this.hasPlotTarget || this.pointsValue.length === 0) return
    // Read the points once: Stimulus value getters re-run JSON.parse on every
    // access, and nearestPoint runs for every chart on every pointermove.
    this.points = this.pointsValue
    // A sample farther than this (in x-fraction) from the cursor counts as a gap
    // in this metric's data — show the crosshair there but not a stray dot.
    this.gapThreshold = this.computeGapThreshold(this.points)

    this._move = this.onMove.bind(this)
    this._leave = this.broadcastLeave.bind(this)
    this._sync = this.onSync.bind(this)
    this._syncLeave = this.scheduleHide.bind(this)
    this.plotTarget.addEventListener("pointermove", this._move)
    this.plotTarget.addEventListener("pointerleave", this._leave)
    window.addEventListener("chart:hover", this._sync)
    window.addEventListener("chart:leave", this._syncLeave)
  }

  disconnect() {
    if (this.hasPlotTarget) {
      this.plotTarget.removeEventListener("pointermove", this._move)
      this.plotTarget.removeEventListener("pointerleave", this._leave)
    }
    window.removeEventListener("chart:hover", this._sync)
    window.removeEventListener("chart:leave", this._syncLeave)
    if (this._hideTimer) clearTimeout(this._hideTimer)
  }

  // Translate the mouse position to a data fraction and broadcast it so every
  // chart (including this one) renders a cursor at the same spot.
  onMove(event) {
    const rect = this.plotTarget.getBoundingClientRect()
    if (rect.width === 0) return
    const frac = Math.min(1, Math.max(0, (event.clientX - rect.left) / rect.width))
    const nearest = this.nearestPoint(frac)
    if (!nearest) return
    window.dispatchEvent(new CustomEvent("chart:hover", { detail: { frac: nearest.x } }))
  }

  broadcastLeave() {
    window.dispatchEvent(new CustomEvent("chart:leave"))
  }

  // Draw this chart's cursor at the broadcast fraction.
  onSync(event) {
    if (!this.points) return
    if (this._hideTimer) { clearTimeout(this._hideTimer); this._hideTimer = null }

    const frac = event.detail.frac
    const nearest = this.nearestPoint(frac)
    if (!nearest) return

    if (this.hasCrosshairTarget) {
      this.crosshairTarget.style.left = `${(frac * 100).toFixed(2)}%`
      this.crosshairTarget.classList.remove("hidden")
    }

    // Inside a gap in this metric (e.g. a sensor dropout) the nearest sample is
    // far from the cursor: keep the shared crosshair but drop this chart's dot
    // and readout so we don't point at a value that isn't there.
    const inGap = Math.abs(nearest.x - frac) > this.gapThreshold
    if (this.hasDotTarget) {
      if (inGap) {
        this.dotTarget.classList.add("hidden")
      } else {
        this.dotTarget.style.left = `${(nearest.x * 100).toFixed(2)}%`
        this.dotTarget.style.top = `${(nearest.y * 100).toFixed(2)}%`
        this.dotTarget.classList.remove("hidden")
      }
    }
    if (this.hasReadoutTarget) {
      this.readoutTarget.textContent = inGap ? "" : (nearest.d ? `${nearest.v} · ${nearest.d}` : nearest.v)
    }
  }

  nearestPoint(frac) {
    let best = null
    let bestDistance = Infinity
    for (const point of this.points) {
      const d = Math.abs(point.x - frac)
      if (d < bestDistance) { bestDistance = d; best = point }
    }
    return best
  }

  // A generous multiple of the mean sample spacing (points are sorted by x):
  // normal samples always sit within it, while a real data gap is several times
  // wider, so only true gaps suppress the dot. Mean spacing (span / count) is
  // used rather than the median so it can't collapse to ~0 on activities with
  // long stationary stretches (many points at the same cumulative distance).
  computeGapThreshold(points) {
    if (points.length < 2) return Infinity
    const span = points[points.length - 1].x - points[0].x
    return Math.max((span / (points.length - 1)) * 4, 0.0001)
  }

  // Debounce the global hide: moving the cursor from one chart to the next fires
  // pointerleave on the first before pointermove on the second, so hiding
  // immediately would blink the whole grid off and back on during the handoff.
  scheduleHide() {
    if (this._hideTimer) clearTimeout(this._hideTimer)
    this._hideTimer = setTimeout(() => { this._hideTimer = null; this.hide() }, 100)
  }

  hide() {
    if (this.hasCrosshairTarget) this.crosshairTarget.classList.add("hidden")
    if (this.hasDotTarget) this.dotTarget.classList.add("hidden")
    if (this.hasReadoutTarget) this.readoutTarget.textContent = ""
  }
}
