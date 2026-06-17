require "rails_helper"

RSpec.describe "Admin::Shade", type: :request do
  let(:admin) { create(:user, :admin) }

  context "as an admin" do
    before { sign_in admin }

    it "renders the shade form" do
      get edit_admin_shade_path
      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Save shade settings")
    end

    it "saves the API key and turns shade on" do
      patch admin_shade_path, params: { setting: { shade_enabled: "1", shade_api_key: "sk_live_abc" } }

      expect(response).to redirect_to(edit_admin_shade_path)
      setting = Setting.instance
      expect(setting.shade_enabled).to be(true)
      expect(setting.shade_api_key).to eq("sk_live_abc")
      expect(Shade.enabled?).to be(true)
    end

    it "keeps the stored key when the field is left blank" do
      Setting.create!(singleton_guard: true, shade_enabled: true, shade_api_key: "sk_live_keep")

      patch admin_shade_path, params: { setting: { shade_enabled: "1", shade_api_key: "" } }

      expect(Setting.instance.shade_api_key).to eq("sk_live_keep")
    end

    it "can turn shade off" do
      Setting.create!(singleton_guard: true, shade_enabled: true, shade_api_key: "sk_live_abc")

      patch admin_shade_path, params: { setting: { shade_enabled: "0", shade_api_key: "" } }

      expect(Setting.instance.shade_enabled).to be(false)
      expect(Shade.enabled?).to be(false)
    end
  end

  it "forbids non-admins" do
    admin
    sign_in create(:user)
    get edit_admin_shade_path
    expect(response).to redirect_to(root_path)
  end
end
