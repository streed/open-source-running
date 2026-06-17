module Integrations
  # Refreshes a connection's OAuth access token in place. An invalid_grant means
  # the user revoked access on the provider side, so we mark the connection
  # revoked rather than retrying forever.
  #
  #   Integrations::RefreshToken.call(connection) #=> Success(connection) | Failure(reason)
  class RefreshToken < ApplicationService
    def initialize(connection)
      @connection = connection
    end

    def call
      return Failure(:no_refresh_token) if @connection.refresh_token.blank?

      refreshed = current_token.refresh!
      @connection.update!(
        access_token: refreshed.token,
        refresh_token: refreshed.refresh_token.presence || @connection.refresh_token,
        token_expires_at: refreshed.expires_at ? Time.at(refreshed.expires_at) : nil,
        status: :connected,
        error_message: nil
      )
      Success(@connection)
    rescue OAuth2::Error => e
      @connection.update!(status: :revoked, error_message: e.message.to_s[0, 500])
      Failure([ :refresh_failed, e.message ])
    end

    private

    def current_token
      OAuth2::AccessToken.new(
        Integrations.oauth_client(@connection.provider),
        @connection.access_token,
        refresh_token: @connection.refresh_token,
        expires_at: @connection.token_expires_at&.to_i
      )
    end
  end
end
