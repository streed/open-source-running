require "oauth2"

# Optional OAuth integrations (Garmin, Suunto) for automatic activity import.
# Mirrors the Shade integration's shape: a code-level registry of static facts
# plus env-driven operator secrets, gated per provider so a self-hoster enables
# only what they've registered. Branch on Integrations.enabled?(:garmin), never
# on a hosted-vs-self-hosted flag (CLAUDE.md configuration rule).
module Integrations
  module_function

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

  # Operator secrets for a provider (config/initializers/integrations.rb).
  def settings(key)
    Rails.application.config.x.integrations&.public_send(key.to_sym)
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
  def oauth_client(key)
    prov = provider(key)
    s = settings(key)
    OAuth2::Client.new(
      s.client_id, s.client_secret,
      site: prov.api_base,
      authorize_url: prov.authorize_url,
      token_url: prov.token_url
    )
  end
end
