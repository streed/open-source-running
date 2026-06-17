require "rails_helper"

RSpec.describe "Admin::Settings", type: :request do
  let(:admin) { create(:user, :admin) }

  context "as an admin" do
    before { sign_in admin }

    it "renders the settings form" do
      get edit_admin_settings_path
      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Save settings")
    end

    it "updates branding and switches to open multi-user access" do
      patch admin_settings_path, params: {
        access_mode: "open",
        setting: { app_name: "Trailhead", app_tagline: "Go run" }
      }

      expect(response).to redirect_to(edit_admin_settings_path)
      expect(AppConfig.name).to eq("Trailhead")
      expect(AppConfig.tagline).to eq("Go run")
      expect(AppConfig.multi_user?).to be(true)
      expect(AppConfig.registration_enabled?).to be(true)
    end

    it "switches to single-user (solo) access" do
      patch admin_settings_path, params: { access_mode: "solo", setting: { app_name: "Solo" } }
      expect(AppConfig.multi_user?).to be(false)
    end
  end

  it "forbids non-admins" do
    admin # ensure an admin exists first
    sign_in create(:user)

    patch admin_settings_path, params: { access_mode: "open" }

    expect(response).to redirect_to(root_path)
    expect(AppConfig.multi_user?).to be(true) # default — unchanged by the blocked request
  end
end
