module Integrations
  # Static facts about a supported provider (endpoints, scope, which adapter
  # handles it). Immutable value object per CLAUDE.md rule 4. Operator secrets
  # are NOT here — they live in env (see Integrations.settings).
  Provider = Data.define(
    :key, :label, :authorize_url, :token_url, :api_base,
    :default_scope, :subscription_key, :adapter_name
  ) do
    def subscription_key? = subscription_key

    def adapter
      Integrations.const_get(adapter_name).new(key)
    end
  end
end
