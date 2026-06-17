module Integrations
  # Manages a signed-in user's provider connections. OmniAuth handles the request
  # phase (POST /auth/:provider); this controller handles the OAuth callback plus
  # listing and disconnecting. The provider redirects back via GET, so CSRF is
  # skipped on the callback.
  class ConnectionsController < ApplicationController
    skip_before_action :authenticate_user!, only: :failure
    skip_before_action :verify_authenticity_token, only: :callback

    def index
      @providers = Integrations.enabled_providers
      @connections = current_user.provider_connections.index_by(&:provider)
    end

    def callback
      auth = request.env["omniauth.auth"]
      return redirect_to(integrations_path, alert: "Could not connect that account.") if auth.blank?

      case Integrations::CompleteConnection.call(user: current_user, provider: params[:provider], auth: auth)
      in Dry::Monads::Result::Success(connection)
        redirect_to integrations_path,
                    notice: "#{connection.label} connected — importing your recent activities…"
      in Dry::Monads::Result::Failure
        redirect_to integrations_path, alert: "Could not connect that account."
      end
    end

    def destroy
      connection = current_user.provider_connections.find(params[:id])
      authorize connection
      connection.destroy
      redirect_to integrations_path, notice: "#{connection.label} disconnected."
    end

    # OmniAuth failure phase (bad state, user declined, provider error).
    def failure
      redirect_to integrations_path, alert: "Connection was cancelled or failed."
    end
  end
end
