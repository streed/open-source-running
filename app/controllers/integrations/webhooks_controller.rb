module Integrations
  # Receives provider push notifications (Garmin pings, Suunto workout
  # notifications). These are unauthenticated, session-less, server-to-server
  # POSTs, so this controller bypasses Devise and CSRF entirely. We acknowledge
  # fast and do the actual pull in a background job. Throttled in Rack::Attack.
  #
  # Authenticity: the payload alone is NOT proof of origin — the security-sensitive
  # decision (which connection/user to act on) must never be made solely from
  # attacker-controllable identifiers (audit MEDIUM-1). When the operator has
  # configured a per-provider webhook secret (Integrations.webhook_token), we
  # require it (constant-time) before doing anything; otherwise we fall back to
  # accepting the ping (back-compat) but still never fetch off-provider URLs (the
  # adapter's host allowlist + the client's disabled redirects guard SSRF).
  class WebhooksController < ActionController::Base
    skip_forgery_protection

    def create
      provider = params[:provider]
      return head(:not_found) unless Integrations.enabled?(provider)
      return head(:unauthorized) unless authentic?(provider)

      Integrations.adapter(provider).webhook_events(request).each do |event|
        connection = connection_for(provider, event[:external_user_id])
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

    private

    # Verify the operator-configured shared secret, presented either as the
    # `X-Webhook-Token` header or a `?token=` query param, in constant time. Read
    # from the header/query string only — never `params` — so we don't consume the
    # raw request body the adapter parses. No configured secret → accept (the
    # SSRF/redirect controls still apply).
    def authentic?(provider)
      expected = Integrations.webhook_token(provider)
      return true if expected.blank?

      presented = request.get_header("HTTP_X_WEBHOOK_TOKEN").presence ||
                  request.query_parameters["token"].presence
      presented.present? &&
        ActiveSupport::SecurityUtils.secure_compare(presented.to_s, expected.to_s)
    end

    # Resolve the connected ProviderConnection for this external account. A
    # partial unique index keeps this to at most one connected row; we still
    # refuse to act if somehow more than one matches rather than picking
    # arbitrarily (audit D-2).
    def connection_for(provider, external_user_id)
      return if external_user_id.blank?

      matches = ProviderConnection.connected
                                  .where(provider: provider, external_user_id: external_user_id)
                                  .limit(2).to_a
      matches.size == 1 ? matches.first : nil
    end
  end
end
