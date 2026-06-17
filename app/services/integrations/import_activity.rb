module Integrations
  # Pulls a single activity from a provider and feeds it into the shared import
  # pipeline. Tokens are refreshed first if they're about to expire. An already
  # imported activity is a Success(:duplicate), not an error.
  #
  #   Integrations::ImportActivity.call(connection, external_id, download_ref:)
  #     #=> Success(activity | :duplicate) | Failure(reason)
  class ImportActivity < ApplicationService
    def initialize(connection, external_id, download_ref: nil, adapter: nil)
      @connection = connection
      @external_id = external_id.to_s
      @download_ref = download_ref
      @adapter = adapter
    end

    def call
      return Failure(:not_connected) unless @connection.connected?

      refresh_if_needed
      download = adapter.fetch_activity(@connection, @external_id, download_ref: @download_ref)

      case Activities::CreateFromImport.call(
        user: @connection.user, data: download.data, format: download.format,
        provider: @connection.provider, external_id: @external_id
      )
      in Dry::Monads::Result::Success(activity)
        @connection.mark_synced!
        Success(activity)
      in Dry::Monads::Result::Failure(:duplicate)
        Success(:duplicate)
      in Dry::Monads::Result::Failure(reason)
        Failure(reason)
      end
    rescue Integrations::Adapter::Error => e
      @connection.mark_error!(e.message)
      Failure([ :download_failed, e.message ])
    end

    private

    def refresh_if_needed
      Integrations::RefreshToken.call(@connection) if @connection.expiring_soon?
    end

    def adapter
      @adapter ||= Integrations.adapter(@connection.provider)
    end
  end
end
