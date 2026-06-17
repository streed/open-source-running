module Integrations
  # Base class for provider adapters. Subclasses translate a provider's specific
  # webhook payloads and download endpoints into our generic shape; the OAuth
  # client and token plumbing are shared. All HTTP goes through an
  # OAuth2::AccessToken so specs can inject a double.
  class Adapter
    class Error < StandardError; end

    def initialize(provider_key)
      @provider_key = provider_key.to_s
    end

    attr_reader :provider_key

    # Parse an inbound webhook request into events:
    #   [{ external_user_id:, external_id:, download_ref: }, ...]
    def webhook_events(_request)
      raise NotImplementedError
    end

    # Download one activity as an Integrations::Download (bytes + format).
    def fetch_activity(_connection, _external_id, download_ref: nil, token: nil)
      raise NotImplementedError
    end

    # External ids of the user's recent activities, for backfill on connect.
    def list_recent(_connection, since:, token: nil)
      []
    end

    private

    def api_base
      Integrations.provider(provider_key).api_base
    end

    # An OAuth2::AccessToken bound to this connection's stored tokens. Refreshing
    # is handled ahead of time by Integrations::RefreshToken.
    def access_token(connection)
      OAuth2::AccessToken.new(
        Integrations.oauth_client(provider_key),
        connection.access_token,
        refresh_token: connection.refresh_token,
        expires_at: connection.token_expires_at&.to_i
      )
    end

    def parse_json(body)
      JSON.parse(body.to_s)
    rescue JSON::ParserError
      {}
    end
  end
end
