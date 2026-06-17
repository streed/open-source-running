module Integrations
  # Persists (or refreshes) a user's provider connection from an OmniAuth auth
  # hash, then kicks off a backfill of their recent activities.
  #
  #   Integrations::CompleteConnection.call(user:, provider:, auth:)
  #     #=> Success(connection) | Failure(reason)
  class CompleteConnection < ApplicationService
    def initialize(user:, provider:, auth:)
      @user = user
      @provider = provider.to_s
      @auth = auth || {}
    end

    def call
      return Failure(:unknown_provider) unless Integrations.provider(@provider)
      return Failure(:missing_uid) if external_user_id.blank?
      return Failure(:missing_token) if credentials["token"].blank?

      connection = upsert!
      Integrations::BackfillJob.perform_later(connection.id)
      Success(connection)
    rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique
      # The external account is already linked to another user (uniqueness
      # guard / partial unique index). Refuse rather than hijack the link.
      Failure(:already_linked)
    end

    private

    def upsert!
      connection = @user.provider_connections.find_or_initialize_by(provider: @provider)
      connection.update!(
        external_user_id: external_user_id,
        access_token: credentials["token"],
        refresh_token: credentials["refresh_token"],
        token_expires_at: expires_at,
        scopes: credentials["scope"].presence || Integrations.provider(@provider).default_scope,
        status: :connected,
        error_message: nil
      )
      connection
    end

    def credentials
      @auth["credentials"] || {}
    end

    def external_user_id
      @auth["uid"].to_s
    end

    def expires_at
      raw = credentials["expires_at"]
      raw.present? ? Time.at(raw.to_i) : nil
    end
  end
end
