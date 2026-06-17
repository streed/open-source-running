# Wires the OmniAuth middleware for the Garmin/Suunto account-LINKING flows (an
# already-signed-in user connecting their account to import activities) — not
# "sign in with Garmin", so Devise login is untouched.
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

# Credentials are resolved per-request via a setup phase (Integrations.settings →
# AppConfig → ENV/DB) rather than baked in at boot, so a provider configured from
# the admin dashboard works without a restart. A provider with no credentials
# simply fails the OAuth handshake (→ our failure page); the connect UI only
# offers providers that Integrations.enabled? reports as ready.
Rails.application.config.middleware.use OmniAuth::Builder do
  strategies = {
    "garmin" => OmniAuth::Strategies::Garmin,
    "suunto" => OmniAuth::Strategies::Suunto
  }

  Integrations::PROVIDERS.each_value do |prov|
    provider strategies.fetch(prov.key),
             setup: lambda { |env|
               creds = Integrations.settings(prov.key)
               options = env["omniauth.strategy"].options
               options[:client_id] = creds&.client_id
               options[:client_secret] = creds&.client_secret
               options[:scope] = prov.default_scope
               options[:client_options] = {
                 site: prov.api_base,
                 authorize_url: prov.authorize_url,
                 token_url: prov.token_url
               }
             }
  end
end
