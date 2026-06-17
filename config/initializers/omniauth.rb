# Wires the OmniAuth middleware for the enabled providers only. These are
# account-LINKING flows for an already-signed-in user (to import their
# activities) — not "sign in with Garmin", so Devise login is untouched.
require Rails.root.join("lib/omniauth/strategies/garmin").to_s
require Rails.root.join("lib/omniauth/strategies/suunto").to_s

# The connect button POSTs (omniauth-rails_csrf_protection enforces this).
OmniAuth.config.allowed_request_methods = %i[post]
OmniAuth.config.logger = Rails.logger
# Render our own failure page instead of raising in dev/test.
OmniAuth.config.failure_raise_out_environments = []

# Only a signed-in user may start a connect; throws to Warden (→ sign in) if not.
OmniAuth.config.before_request_phase = proc do |env|
  env["warden"]&.authenticate!(scope: :user)
end

Rails.application.config.middleware.use OmniAuth::Builder do
  strategies = {
    "garmin" => OmniAuth::Strategies::Garmin,
    "suunto" => OmniAuth::Strategies::Suunto
  }

  Integrations::PROVIDERS.each_value do |prov|
    settings = Rails.application.config.x.integrations.public_send(prov.key.to_sym)
    next unless settings&.enabled && settings.client_id.present? && settings.client_secret.present?

    provider strategies.fetch(prov.key), settings.client_id, settings.client_secret,
             scope: prov.default_scope,
             client_options: {
               site: prov.api_base,
               authorize_url: prov.authorize_url,
               token_url: prov.token_url
             }
  end
end
