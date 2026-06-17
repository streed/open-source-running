require "rails_helper"

RSpec.describe "Integrations::Connections", type: :request do
  let(:user) { create(:user) }

  before { sign_in user }

  describe "GET /integrations" do
    it "renders the hub with the Strava import option" do
      get integrations_path
      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Import from Strava")
    end
  end

  describe "GET /auth/:provider/callback" do
    let(:auth) do
      OmniAuth::AuthHash.new(
        "uid" => "garmin-1",
        "credentials" => { "token" => "at", "refresh_token" => "rt", "expires_at" => 1.hour.from_now.to_i }
      )
    end

    it "stores the connection from the OmniAuth hash and backfills" do
      expect do
        get integration_callback_path(provider: "garmin"), env: { "omniauth.auth" => auth }
      end.to change(user.provider_connections, :count).by(1)
        .and have_enqueued_job(Integrations::BackfillJob)

      expect(response).to redirect_to(integrations_path)
      expect(user.provider_connections.find_by(provider: "garmin").external_user_id).to eq("garmin-1")
    end

    it "redirects with an alert when the auth hash is missing" do
      get integration_callback_path(provider: "garmin")
      expect(response).to redirect_to(integrations_path)
      expect(flash[:alert]).to be_present
    end
  end

  describe "DELETE /integrations/connections/:id" do
    it "disconnects the account" do
      connection = user.provider_connections.create!(provider: "garmin", external_user_id: "g1")
      expect { delete integrations_connection_path(connection) }.to change(user.provider_connections, :count).by(-1)
      expect(response).to redirect_to(integrations_path)
    end

    it "won't disconnect another user's connection" do
      other = create(:user).provider_connections.create!(provider: "garmin", external_user_id: "x")
      expect { delete integrations_connection_path(other) }.not_to change(ProviderConnection, :count)
      expect(response).to have_http_status(:not_found)
    end
  end

  context "when signed out" do
    before { sign_out user }

    it "requires sign in for the hub" do
      get integrations_path
      expect(response).to redirect_to(new_user_session_path)
    end
  end
end
