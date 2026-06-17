require "omniauth-oauth2"

module OmniAuth
  module Strategies
    # Suunto Cloud API — OAuth 2.0. The token response carries the Suunto
    # username in its `user` field, which is the stable id we key webhooks on.
    class Suunto < OmniAuth::Strategies::OAuth2
      option :name, "suunto"

      uid { access_token.params["user"] }

      info { { nickname: access_token.params["user"] } }

      def callback_url
        full_host + script_name + callback_path
      end
    end
  end
end
