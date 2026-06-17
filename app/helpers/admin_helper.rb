module AdminHelper
  # The access mode (solo/open/closed) currently in effect, for pre-selecting the
  # settings radios. The inverse of Settings::Apply::ACCESS_MODES.
  def current_access_mode
    return "solo" unless AppConfig.multi_user?

    AppConfig.registration_enabled? ? "open" : "closed"
  end

  # Small on/off pill for capability and status rows.
  def status_chip(enabled, on: "On", off: "Off")
    content_tag(:span, enabled ? on : off, class: enabled ? "chip chip-accent" : "chip")
  end
end
