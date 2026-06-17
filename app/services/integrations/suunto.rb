module Integrations
  # Suunto Cloud API adapter.
  #
  # Suunto POSTs `username` + `workoutid` on each new sync. The Cloud API is
  # fronted by Azure API Management, so every data request needs the operator's
  # subscription key in addition to the user's bearer token. Suunto can export a
  # workout's GPS track directly as GPX.
  class Suunto < Adapter
    def webhook_events(request)
      username = request.params["username"].presence
      workout_id = request.params["workoutid"].presence
      return [] if username.blank? || workout_id.blank?

      [ { external_user_id: username.to_s, external_id: workout_id.to_s, download_ref: nil } ]
    end

    def fetch_activity(connection, external_id, download_ref: nil, token: nil)
      token ||= access_token(connection)
      workout = ERB::Util.url_encode(external_id.to_s)
      response = token.get("#{api_base}/v2/workout/exportGpx/#{workout}", headers: subscription_headers)
      Download.new(format: :gpx, data: response.body)
    rescue OAuth2::Error, Faraday::Error => e
      raise Error, "suunto download failed: #{e.message}"
    end

    def list_recent(connection, since:, token: nil)
      token ||= access_token(connection)
      response = token.get(
        "#{api_base}/v2/workouts",
        headers: subscription_headers,
        params: { since: (since.to_i * 1000) }
      )
      Array(parse_json(response.body)["payload"]).filter_map { |w| w["workoutKey"].to_s.presence }
    rescue OAuth2::Error, Faraday::Error
      []
    end

    private

    def subscription_headers
      key = Integrations.settings(:suunto)&.subscription_key
      key.present? ? { "Ocp-Apim-Subscription-Key" => key } : {}
    end
  end
end
