import { Controller } from "@hotwired/stimulus"

// Reloads the enclosing <turbo-frame> on an interval so a running import's
// progress updates in place — just that frame, never the whole page. This
// element is only rendered while the import is still running, so once a reload
// brings back the "complete"/"failed" frame the controller is gone and the
// polling stops on its own (no broadcasts / Action Cable needed). A one-shot
// timer re-armed on each reconnect keeps requests strictly sequential.
export default class extends Controller {
  static values = {
    url: String,
    interval: { type: Number, default: 2500 }
  }

  connect() {
    this.frame = this.element.closest("turbo-frame")
    this.timer = setTimeout(() => this.reload(), this.intervalValue)
  }

  disconnect() {
    clearTimeout(this.timer)
  }

  reload() {
    if (!this.frame) return

    // First tick sets the src (which fetches); later ticks re-fetch that src.
    if (this.frame.src) {
      this.frame.reload()
    } else {
      this.frame.src = this.urlValue
    }
  }
}
