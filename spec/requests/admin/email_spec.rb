require "rails_helper"

RSpec.describe "Admin::Email", type: :request do
  let(:admin) { create(:user, :admin) }

  context "as an admin" do
    before { sign_in admin }

    it "renders the email form" do
      get edit_admin_email_path
      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Save email settings")
    end

    it "saves SMTP settings and turns email on" do
      patch admin_email_path, params: {
        setting: { email_backend: "smtp", smtp_address: "smtp.example.com",
                   smtp_password: "secret", mail_from: "hi@example.com" }
      }

      expect(response).to redirect_to(edit_admin_email_path)
      setting = Setting.instance
      expect(setting.email_backend).to eq("smtp")
      expect(setting.smtp_password).to eq("secret")
      expect(AppConfig.email_enabled?).to be(true)
    end
  end

  it "forbids non-admins" do
    admin
    sign_in create(:user)
    get edit_admin_email_path
    expect(response).to redirect_to(root_path)
  end
end
