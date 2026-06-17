module Integrations
  # Garmin Connect Activity API adapter.
  #
  # Garmin pushes an "activity file" ping when a user syncs a new activity; the
  # ping carries a one-shot callbackURL we GET (with the user's token) to pull
  # the file. Garmin delivers FIT, which we decode via Fit::Parser.
  class Garmin < Adapter
    # The callback URL comes from an unauthenticated webhook, but we fetch it WITH
    # the user's bearer token — so restrict it to Garmin hosts to avoid SSRF and
    # leaking the token to a forged URL.
    ALLOWED_HOST = /\A([a-z0-9-]+\.)*garmin\.com\z/i

    def webhook_events(request)
      payload = parse_json(request.body.read)
      Array(payload["activityFiles"]).filter_map do |file|
        callback = file["callbackURL"]
        next if callback.blank?

        {
          external_user_id: file["userId"].to_s,
          external_id: file["activityId"].to_s.presence || file["summaryId"].to_s,
          download_ref: callback
        }
      end
    end

    def fetch_activity(connection, _external_id, download_ref: nil, token: nil)
      raise Error, "garmin activity requires a callback URL" if download_ref.blank?
      raise Error, "refusing to fetch off-Garmin URL" unless garmin_url?(download_ref)

      token ||= access_token(connection)
      response = token.get(download_ref)
      Download.new(format: :fit, data: response.body)
    rescue OAuth2::Error, Faraday::Error => e
      raise Error, "garmin download failed: #{e.message}"
    end

    # Garmin backfill is request/push based (you POST a backfill request and the
    # files arrive via the same ping webhook), so there is nothing to pull here.
    def list_recent(_connection, since:, token: nil)
      []
    end

    private

    def garmin_url?(url)
      uri = URI.parse(url.to_s)
      uri.scheme == "https" && uri.host&.match?(ALLOWED_HOST)
    rescue URI::InvalidURIError
      false
    end
  end
end
