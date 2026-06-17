import { Controller } from "@hotwired/stimulus"

// Toggles dark/light and persists the choice. The initial theme is applied by a
// tiny inline <head> script (see the layout) so there's no flash before Stimulus
// loads. Icons are toggled via the `dark:`/`block`/`hidden` utilities in markup.
export default class extends Controller {
  toggle() {
    const isDark = document.documentElement.classList.toggle("dark")
    try {
      localStorage.setItem("theme", isDark ? "dark" : "light")
    } catch (_e) {
      // ignore storage errors (private mode, etc.)
    }
  }
}
