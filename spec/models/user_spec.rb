require "rails_helper"

RSpec.describe User do
  it { is_expected.to have_many(:activities).dependent(:destroy) }

  describe "admin" do
    it "is not flagged admin until persisted" do
      expect(build(:user).admin?).to be(false)
    end

    it "promotes the first account on a fresh instance to admin" do
      expect(create(:user)).to be_admin
    end

    it "promotes the first account even when admin: false is requested" do
      expect(create(:user, admin: false)).to be_admin
    end

    it "leaves later accounts as regular users" do
      create(:user)
      expect(create(:user)).not_to be_admin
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

  describe "time zone validation" do
    it "accepts a Rails zone name, a raw IANA identifier, and UTC" do
      expect(build(:user, time_zone: "Eastern Time (US & Canada)")).to be_valid
      expect(build(:user, time_zone: "America/New_York")).to be_valid
      expect(build(:user, time_zone: "UTC")).to be_valid
    end

    it "rejects an unrecognized zone (which would otherwise crash every request)" do
      user = build(:user, time_zone: "Totally/Bogus")
      expect(user).not_to be_valid
      expect(user.errors.attribute_names).to include(:time_zone)
    end

    it "rejects a blank zone" do
      expect(build(:user, time_zone: "")).not_to be_valid
    end
  end

  describe "#onboarded?" do
    it "is true once onboarded_at is stamped" do
      expect(build(:user, onboarded_at: Time.current)).to be_onboarded
      expect(build(:user, :needs_onboarding)).not_to be_onboarded
    end
  end

  describe "onboarding-context validations" do
    it "requires weight and both heart rates only in the :onboarding context" do
      user = build(:user, :needs_onboarding, weight_kg: nil, max_heart_rate: nil, resting_heart_rate: nil)

      expect(user).to be_valid # default context leaves them optional
      expect(user).not_to be_valid(:onboarding)
      expect(user.errors.attribute_names).to include(:weight_kg, :max_heart_rate, :resting_heart_rate)
    end

    it "passes the :onboarding context once the details are present" do
      user = build(:user, :needs_onboarding, weight_kg: 70, max_heart_rate: 190, resting_heart_rate: 50)
      expect(user).to be_valid(:onboarding)
    end

    it "still enforces numericality in the :onboarding context" do
      user = build(:user, :needs_onboarding, weight_kg: 70, max_heart_rate: 400, resting_heart_rate: 50)
      expect(user).not_to be_valid(:onboarding)
      expect(user.errors.attribute_names).to include(:max_heart_rate)
    end
  end
end
