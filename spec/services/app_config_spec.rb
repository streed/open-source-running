require "rails_helper"

RSpec.describe AppConfig do
  # Restore ENV after any example that pins a variable.
  around do |example|
    snapshot = ENV.to_hash
    example.run
  ensure
    ENV.replace(snapshot)
  end

  describe "setting precedence (ENV > Setting > default)" do
    it "uses the hardcoded default when nothing is configured" do
      expect(described_class.name).to eq("Open Source Running")
    end

    it "prefers a stored Setting over the default" do
      Setting.create!(singleton_guard: true, app_name: "Stored Name")
      expect(described_class.name).to eq("Stored Name")
    end

    it "prefers an explicit ENV var over the stored Setting" do
      Setting.create!(singleton_guard: true, app_name: "Stored Name")
      ENV["APP_NAME"] = "Env Name"
      expect(described_class.name).to eq("Env Name")
    end
  end

  describe "#require_email_confirmation?" do
    it "is false when email is disabled, even if the setting asks for it" do
      allow(described_class).to receive(:email_enabled?).and_return(false)
      Setting.create!(singleton_guard: true, require_email_confirmation: true)
      expect(described_class.require_email_confirmation?).to be(false)
    end

    it "honors the setting when email is enabled" do
      allow(described_class).to receive(:email_enabled?).and_return(true)
      Setting.create!(singleton_guard: true, require_email_confirmation: true)
      expect(described_class.require_email_confirmation?).to be(true)
    end
  end

  describe "#registration_enabled?" do
    it "locks signups after the first user in single-user mode" do
      Setting.create!(singleton_guard: true, multi_user: false, registration_enabled: true)
      expect(described_class.registration_enabled?).to be(true)
      create(:user)
      expect(described_class.registration_enabled?).to be(false)
    end

    it "stays open in multi-user mode after the first user" do
      Setting.create!(singleton_guard: true, multi_user: true, registration_enabled: true)
      create(:user)
      expect(described_class.registration_enabled?).to be(true)
    end
  end

  describe "#setup_completed?" do
    it "is false on a fresh instance" do
      expect(described_class.setup_completed?).to be(false)
    end

    it "is true once the wizard stamps the setting" do
      Setting.create!(singleton_guard: true, setup_completed_at: Time.current)
      expect(described_class.setup_completed?).to be(true)
    end

    it "treats a pre-existing account as already set up (legacy installs)" do
      create(:user)
      expect(described_class.setup_completed?).to be(true)
    end
  end

  describe "#env_locked?" do
    it "reflects whether the backing ENV var is set" do
      expect(described_class.env_locked?(:app_name)).to be(false)
      ENV["APP_NAME"] = "x"
      expect(described_class.env_locked?(:app_name)).to be(true)
    end
  end
end
