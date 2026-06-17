module Integrations
  # Periodically (sidekiq-cron, see config/schedule.yml) refreshes tokens that
  # are close to expiring, so webhook imports never race a dead token. No-op when
  # nothing is connected.
  class RefreshTokensJob < ApplicationJob
    queue_as :default

    def perform
      ProviderConnection.needing_refresh.find_each do |connection|
        Integrations::RefreshToken.call(connection)
      end
    end
  end
end
