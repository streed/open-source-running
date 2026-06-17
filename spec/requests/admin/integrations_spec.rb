require "rails_helper"

RSpec.describe "Admin::Integrations", type: :request do
  let(:admin) { create(:user, :admin) }

  context "as an admin" do
    before { sign_in admin }

    it "renders the integrations form for both providers" do
      get edit_admin_integrations_path
      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Garmin Connect")
      expect(response.body).to include("Suunto")
    end

    it "saves Garmin credentials and enables the provider" do
      patch admin_integrations_path, params: {
        garmin: { enabled: "1", client_id: "cid", client_secret: "csec" },
        suunto: {}
      }

      expect(response).to redirect_to(edit_admin_integrations_path)
      expect(Integrations.enabled?(:garmin)).to be(true)
      expect(Setting.instance.garmin_client_secret).to eq("csec")
    end
  end

  it "forbids non-admins" do
    admin
    sign_in create(:user)
    patch admin_integrations_path, params: { garmin: {}, suunto: {} }
    expect(response).to redirect_to(root_path)
  end
end
