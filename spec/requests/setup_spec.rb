require "rails_helper"

RSpec.describe "First-run setup", type: :request do
  context "before setup is complete" do
    it "forces other pages to the wizard" do
      get root_path
      expect(response).to redirect_to(setup_path)
    end

    it "renders the wizard" do
      get setup_path
      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Finish setup")
    end

    it "creates the first admin, applies settings, and signs in" do
      expect {
        post setup_path, params: {
          access_mode: "solo",
          setting: { app_name: "My Tracker" },
          user: {
            name: "Admin",
            email: "admin@example.com",
            password: "password123",
            password_confirmation: "password123",
            time_zone: "UTC"
          }
        }
      }.to change(User, :count).by(1)

      admin = User.last
      expect(admin).to be_admin
      expect(admin.confirmed_at).to be_present
      expect(AppConfig.setup_completed?).to be(true)
      expect(AppConfig.name).to eq("My Tracker")
      expect(AppConfig.multi_user?).to be(false)
      expect(response).to redirect_to("/")
    end

    it "routes the new admin through onboarding before the dashboard" do
      post setup_path, params: {
        access_mode: "solo",
        user: {
          name: "Admin", email: "admin@example.com",
          password: "password123", password_confirmation: "password123", time_zone: "UTC"
        }
      }

      # The founding admin is a new account, so they aren't grandfathered: the
      # gate holds them on the onboarding step until they give us weight + HR.
      expect(User.last).not_to be_onboarded
      get root_path
      expect(response).to redirect_to(onboarding_path)
    end

    it "re-renders without completing setup when the account is invalid" do
      expect {
        post setup_path, params: {
          access_mode: "solo",
          user: { email: "not-an-email", password: "x", password_confirmation: "y" }
        }
      }.not_to change(User, :count)

      expect(response).to have_http_status(:unprocessable_content)
      expect(AppConfig.setup_completed?).to be(false)
    end
  end

  context "after setup is complete" do
    before { complete_setup! }

    it "redirects the wizard away" do
      get setup_path
      expect(response).to redirect_to(root_path)
    end

    it "refuses to create a second admin" do
      expect {
        post setup_path, params: {
          user: { email: "second@example.com", password: "password123", password_confirmation: "password123" }
        }
      }.not_to change(User, :count)
      expect(response).to redirect_to(root_path)
    end
  end
end
