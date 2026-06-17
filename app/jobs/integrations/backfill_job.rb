module Integrations
  # On connect, pull the user's recent activities so their history shows up
  # without waiting for new syncs. Providers that only push (Garmin) return an
  # empty list here and rely on the webhook instead.
  class BackfillJob < ApplicationJob
    queue_as :default

    DEFAULT_WINDOW = 30.days

    def perform(connection_id, since: nil)
      connection = ProviderConnection.find_by(id: connection_id)
      return unless connection&.connected?

      since_time = since ? Time.zone.parse(since) : DEFAULT_WINDOW.ago
      Integrations.adapter(connection.provider).list_recent(connection, since: since_time).each do |external_id|
        Integrations::ImportActivityJob.perform_later(connection.id, external_id)
      end
    rescue Integrations::Adapter::Error => e
      connection&.mark_error!(e.message)
    end
  end
end
