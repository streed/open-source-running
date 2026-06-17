module Integrations
  # Receives provider push notifications (Garmin pings, Suunto workout
  # notifications). These are unauthenticated, session-less, server-to-server
  # POSTs, so this controller bypasses Devise and CSRF entirely. We acknowledge
  # fast and do the actual pull in a background job. Throttled in Rack::Attack.
  class WebhooksController < ActionController::Base
    skip_forgery_protection

    def create
      provider = params[:provider]
      return head(:not_found) unless Integrations.enabled?(provider)

      Integrations.adapter(provider).webhook_events(request).each do |event|
        connection = ProviderConnection.connected.find_by(
          provider: provider, external_user_id: event[:external_user_id]
        )
        next unless connection

        Integrations::ImportActivityJob.perform_later(
          connection.id, event[:external_id], event[:download_ref]
        )
      end

      head :ok
    rescue Integrations::Adapter::Error
      # Don't ask the provider to retry on a payload we couldn't parse.
      head :ok
    end
  end
end
