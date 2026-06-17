module Integrations
  # Thin wrapper around Integrations::ImportActivity (CLAUDE.md rule 6). Enqueued
  # by the provider webhook for each new activity, and by BackfillJob on connect.
  class ImportActivityJob < ApplicationJob
    queue_as :default

    def perform(connection_id, external_id, download_ref = nil)
      connection = ProviderConnection.find_by(id: connection_id)
      return unless connection

      Integrations::ImportActivity.call(connection, external_id, download_ref: download_ref)
    end
  end
end
