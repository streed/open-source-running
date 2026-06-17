require "omniauth-oauth2"

module OmniAuth
  module Strategies
    # Garmin Connect Developer Program — OAuth 2.0 with PKCE. Endpoints, scope and
    # credentials are supplied at registration (config/initializers/omniauth.rb).
    # We only sign in to LINK the account (import activities), never to replace
    # Devise login.
    class Garmin < OmniAuth::Strategies::OAuth2
      option :name, "garmin"
      option :pkce, true

      uid { user_id }

      info { { name: user_id } }

      # Garmin doesn't return the user id in the token response; fetch it from the
      # User ID endpoint with the freshly minted token.
      def user_id
        @user_id ||= access_token.get("/wellness-api/rest/user/id").parsed["userId"]
      rescue ::OAuth2::Error, ::Faraday::Error
        nil
      end

      # Fixed callback URL (Garmin requires an exact, pre-registered redirect_uri).
      def callback_url
        full_host + script_name + callback_path
      end
    end
  end
end
