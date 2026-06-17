import { Controller } from "@hotwired/stimulus"

// Hover interactivity for the server-rendered SVG charts: a crosshair + dot
// track the mouse along the plot and a readout shows the value + distance at the
// nearest point. Points are normalized fractions (0..1) so they line up with the
// rendered line regardless of size.
export default class extends Controller {
  static values = { points: Array }
  static targets = ["plot", "crosshair", "dot", "readout"]

  connect() {
    if (!this.hasPlotTarget || this.pointsValue.length === 0) return
    this._move = this.onMove.bind(this)
    this._leave = this.hide.bind(this)
    this.plotTarget.addEventListener("pointermove", this._move)
    this.plotTarget.addEventListener("pointerleave", this._leave)
  }

  disconnect() {
    if (!this.hasPlotTarget) return
    this.plotTarget.removeEventListener("pointermove", this._move)
    this.plotTarget.removeEventListener("pointerleave", this._leave)
  }

  onMove(event) {
    const rect = this.plotTarget.getBoundingClientRect()
    if (rect.width === 0) return
    const frac = Math.min(1, Math.max(0, (event.clientX - rect.left) / rect.width))

    let best = this.pointsValue[0]
    let bestDistance = Infinity
    for (const point of this.pointsValue) {
      const d = Math.abs(point.x - frac)
      if (d < bestDistance) { bestDistance = d; best = point }
    }

    const left = `${(best.x * 100).toFixed(2)}%`
    if (this.hasCrosshairTarget) {
      this.crosshairTarget.style.left = left
      this.crosshairTarget.classList.remove("hidden")
    }
    if (this.hasDotTarget) {
      this.dotTarget.style.left = left
      this.dotTarget.style.top = `${(best.y * 100).toFixed(2)}%`
      this.dotTarget.classList.remove("hidden")
    }
    if (this.hasReadoutTarget) {
      this.readoutTarget.textContent = best.d ? `${best.v} · ${best.d}` : best.v
    }
  }

  hide() {
    if (this.hasCrosshairTarget) this.crosshairTarget.classList.add("hidden")
    if (this.hasDotTarget) this.dotTarget.classList.add("hidden")
    if (this.hasReadoutTarget) this.readoutTarget.textContent = ""
  }
}
