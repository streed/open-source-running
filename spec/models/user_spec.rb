require "rails_helper"

RSpec.describe User do
  it { is_expected.to have_many(:activities).dependent(:destroy) }

  describe "admin" do
    it "defaults to non-admin" do
      expect(build(:user).admin?).to be(false)
    end
  end

  describe "auto-confirmation" do
    it "confirms new users when email confirmation is not required" do
      allow(AppConfig).to receive(:require_email_confirmation?).and_return(false)
      user = create(:user, confirmed_at: nil)
      expect(user.confirmed_at).to be_present
    end

    it "confirms new users when email is disabled entirely" do
      allow(AppConfig).to receive(:email_enabled?).and_return(false)
      user = create(:user, confirmed_at: nil)
      expect(user.confirmed_at).to be_present
    end
  end

  describe "#display_name" do
    it "prefers the name, then the email local part" do
      expect(build(:user, name: "Sam").display_name).to eq("Sam")
      expect(build(:user, name: nil, email: "runner@example.com").display_name).to eq("runner")
    end
  end

  describe "#imperial?" do
    it "reflects the unit preference" do
      expect(build(:user, unit_preference: "imperial")).to be_imperial
      expect(build(:user, unit_preference: "metric")).not_to be_imperial
    end
  end
end
