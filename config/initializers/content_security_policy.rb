# Be sure to restart your server when you modify this file.

# Application-wide Content Security Policy. The app serves no inline <script> or
# event-handler attributes and vendors its JS (Leaflet + importmap modules are
# same-origin), so script-src stays locked to :self with a per-request nonce for
# the importmap's inline tags (importmap-rails wires the nonce automatically via
# csp_meta_tag in the layout). Inline style="" attributes are used heavily (and
# Turbo injects styles), so style-src keeps 'unsafe_inline'; OpenStreetMap raster
# tiles are fetched as https images. This is the missing last line of defence
# against XSS/clickjacking (audit hardening) — all output is already auto-escaped,
# so it should not change current behaviour.
Rails.application.configure do
  config.content_security_policy do |policy|
    policy.default_src     :self
    policy.base_uri        :self
    policy.font_src        :self, :data
    policy.img_src         :self, :data, :https
    policy.object_src      :none
    policy.script_src      :self
    policy.style_src       :self, :unsafe_inline
    policy.connect_src     :self, :https
    policy.frame_ancestors :self
    policy.form_action     :self
  end

  # Nonce the importmap's inline <script> tags (script-src only; adding style-src
  # here would void the 'unsafe_inline' the inline style attributes rely on).
  config.content_security_policy_nonce_generator = ->(request) { request.session.id.to_s }
  config.content_security_policy_nonce_directives = %w[script-src]
end
