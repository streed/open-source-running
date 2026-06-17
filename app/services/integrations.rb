require "oauth2"

# Optional OAuth integrations (Garmin, Suunto) for automatic activity import.
# Mirrors the Shade integration's shape: a code-level registry of static facts
# plus env-driven operator secrets, gated per provider so a self-hoster enables
# only what they've registered. Branch on Integrations.enabled?(:garmin), never
# on a hosted-vs-self-hosted flag (CLAUDE.md configuration rule).
module Integrations
  module_function

  # Resolved per-provider operator credentials (ENV → DB Setting, via AppConfig).
  # subscription_key is Suunto-only (nil for providers that don't use one).
  Credentials = Data.define(:enabled, :client_id, :client_secret, :subscription_key)

  PROVIDERS = {
    "garmin" => Provider.new(
      key: "garmin",
      label: "Garmin Connect",
      authorize_url: "https://connect.garmin.com/oauth2Confirm",
      token_url: "https://diauth.garmin.com/di-oauth2-service/oauth/token",
      api_base: "https://apis.garmin.com",
      default_scope: "ACTIVITY_EXPORT",
      subscription_key: false,
      adapter_name: "Garmin"
    ),
    "suunto" => Provider.new(
      key: "suunto",
      label: "Suunto",
      authorize_url: "https://cloudapi-oauth.suunto.com/oauth/authorize",
      token_url: "https://cloudapi-oauth.suunto.com/oauth/token",
      api_base: "https://cloudapi.suunto.com",
      default_scope: "workout",
      subscription_key: true,
      adapter_name: "Suunto"
    )
  }.freeze

  def provider(key)
    PROVIDERS[key.to_s]
  end

  # Alias used by ProviderConnection#label.
  def config(key)
    provider(key)
  end

  # Operator credentials for a provider, resolved ENV → DB (AppConfig). Set via
  # ENV or the admin dashboard; ENV wins.
  def settings(key)
    AppConfig.integration(key)
  end

  # Configured AND turned on — like Shade.enabled?.
  def enabled?(key)
    s = settings(key)
    provider(key).present? && !!s&.enabled && s.client_id.present? && s.client_secret.present?
  end

  def enabled_providers
    PROVIDERS.values.select { |p| enabled?(p.key) }
  end

  def any_enabled?
    PROVIDERS.each_key.any? { |key| enabled?(key) }
  end

  def adapter(key)
    provider(key)&.adapter
  end

  # OAuth2 client for token refresh + authenticated API calls — the same library
  # OmniAuth uses under the hood, so tokens it issues round-trip cleanly.
  #
  # max_redirects: 0 disables redirect-following on every request this client
  # makes. Garmin activity downloads start from an attacker-supplied (webhook)
  # callbackURL that we restrict to *.garmin.com; without this, the oauth2 gem
  # would follow up to 5 redirects WITHOUT re-checking that allowlist, letting a
  # garmin.com open-redirect bounce the authenticated fetch onto an internal
  # address (SSRF — audit HIGH-1). Token/data endpoints never legitimately
  # redirect, so disabling it is safe. Explicit timeouts bound a slow/huge
  # response (audit MEDIUM-3).
  def oauth_client(key)
    prov = provider(key)
    s = settings(key)
    OAuth2::Client.new(
      s.client_id, s.client_secret,
      site: prov.api_base,
      authorize_url: prov.authorize_url,
      token_url: prov.token_url,
      max_redirects: 0,
      connection_opts: { request: { open_timeout: 10, timeout: 30 } }
    )
  end

  # Optional per-provider shared secret that authenticates inbound webhooks.
  # Resolved ENV (<PROVIDER>_WEBHOOK_TOKEN) → DB Setting, via AppConfig. nil/blank
  # means no secret is configured for this provider.
  def webhook_token(key)
    AppConfig.webhook_token(key)
  end
end
