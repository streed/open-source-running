require "rails_helper"

RSpec.describe "Onboarding", type: :request do
  describe "the gate (require_onboarding)" do
    context "with a signed-in user who hasn't onboarded" do
      let(:user) { create(:user, :needs_onboarding) }

      before { sign_in user }

      it "redirects other pages to the onboarding step" do
        get dashboard_path
        expect(response).to redirect_to(onboarding_path)
      end

      it "lets the onboarding step itself render" do
        get onboarding_path
        expect(response).to have_http_status(:ok)
        expect(response.body).to include("a few details first")
      end

      it "does not gate Devise flows, so the user can still sign out" do
        delete destroy_user_session_path
        expect(response).not_to redirect_to(onboarding_path)
      end
    end

    context "with a signed-in user who has onboarded" do
      let(:user) { create(:user) }

      before { sign_in user }

      it "lets them reach the rest of the app" do
        get dashboard_path
        expect(response).to have_http_status(:ok)
      end

      it "sends them on if they open the onboarding step directly" do
        get onboarding_path
        expect(response).to redirect_to(dashboard_path)
      end
    end

    context "when signed out" do
      before { create(:user) } # so the instance counts as set up

      it "requires sign-in before onboarding (auth gate still runs first)" do
        get onboarding_path
        expect(response).to redirect_to(new_user_session_path)
      end
    end
  end

  describe "PATCH /onboarding" do
    let(:user) { create(:user, :needs_onboarding) }

    before { sign_in user }

    it "saves the details, stamps onboarded_at, and unlocks the app" do
      patch onboarding_path, params: {
        user: { weight_kg: 70.5, max_heart_rate: 190, resting_heart_rate: 50 }
      }

      expect(response).to redirect_to(dashboard_path)
      user.reload
      expect(user.weight_kg).to eq(70.5)
      expect(user.max_heart_rate).to eq(190)
      expect(user.resting_heart_rate).to eq(50)
      expect(user).to be_onboarded

      # The gate now lets them through.
      get dashboard_path
      expect(response).to have_http_status(:ok)
    end

    it "rejects a submission missing required fields and stays un-onboarded" do
      patch onboarding_path, params: { user: { weight_kg: 70.5 } }

      expect(response).to have_http_status(:unprocessable_content)
      user.reload
      expect(user.onboarded_at).to be_nil
      expect(user.weight_kg).to be_nil # nothing persisted on failure
    end

    it "rejects an out-of-range value (numericality still applies)" do
      patch onboarding_path, params: {
        user: { weight_kg: 70, max_heart_rate: 400, resting_heart_rate: 50 }
      }

      expect(response).to have_http_status(:unprocessable_content)
      expect(user.reload.onboarded_at).to be_nil
    end
  end
end
