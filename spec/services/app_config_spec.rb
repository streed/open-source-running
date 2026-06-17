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

  describe "email configuration" do
    it "is off by default" do
      expect(described_class.email_enabled?).to be(false)
      expect(described_class.email_backend).to be_nil
    end

    it "resolves an SMTP backend stored in the Setting" do
      Setting.create!(singleton_guard: true, email_backend: "smtp", smtp_address: "smtp.ex.com")
      expect(described_class.email_backend).to eq("smtp")
      expect(described_class.email_enabled?).to be(true)
      expect(described_class.smtp_settings[:address]).to eq("smtp.ex.com")
    end

    it "ignores a stored backend whose credentials are missing" do
      Setting.create!(singleton_guard: true, email_backend: "smtp") # no address
      expect(described_class.email_backend).to be_nil
      expect(described_class.email_enabled?).to be(false)
    end

    it "lets an ENV backend win over the stored one and reports it pinned" do
      Setting.create!(singleton_guard: true, email_backend: "resend", resend_api_key: "re_db")
      ENV["SMTP_ADDRESS"] = "smtp.env.com"
      expect(described_class.email_backend).to eq("smtp")
      expect(described_class.email_env_pinned?).to be(true)
    end

    it "honors EMAIL_ENABLED=false even with a configured backend" do
      Setting.create!(singleton_guard: true, email_backend: "smtp", smtp_address: "smtp.ex.com")
      ENV["EMAIL_ENABLED"] = "false"
      expect(described_class.email_enabled?).to be(false)
    end

    it "stays off when EMAIL_ENABLED=true but no backend is configured (no lockout)" do
      Setting.create!(singleton_guard: true, require_email_confirmation: true)
      ENV["EMAIL_ENABLED"] = "true"
      expect(described_class.email_enabled?).to be(false)
      expect(described_class.require_email_confirmation?).to be(false)
    end

    it "resolves a Resend backend stored in the Setting" do
      Setting.create!(singleton_guard: true, email_backend: "resend", resend_api_key: "re_db")
      expect(described_class.email_backend).to eq("resend")
      expect(described_class.email_enabled?).to be(true)
      expect(described_class.resend_api_key).to eq("re_db")
    end

    it "ignores a stored Resend backend with no key" do
      Setting.create!(singleton_guard: true, email_backend: "resend")
      expect(described_class.email_backend).to be_nil
    end

    it "resolves a Resend backend pinned via ENV and reports it pinned" do
      ENV["RESEND_API_KEY"] = "re_env"
      expect(described_class.email_backend).to eq("resend")
      expect(described_class.email_enabled?).to be(true)
      expect(described_class.email_env_pinned?).to be(true)
    end

    it "ignores DB SMTP fields once SMTP is pinned via ENV (all-or-nothing)" do
      Setting.create!(singleton_guard: true, email_backend: "smtp",
                      smtp_address: "db.example.com", smtp_user_name: "dbuser", smtp_password: "dbsecret")
      ENV["SMTP_ADDRESS"] = "env.example.com"
      settings = described_class.smtp_settings
      expect(settings[:address]).to eq("env.example.com")
      expect(settings).not_to have_key(:user_name)
      expect(settings).not_to have_key(:password)
    end

    it "falls back to the default port on a non-numeric SMTP_PORT instead of raising" do
      ENV["SMTP_ADDRESS"] = "smtp.ex.com"
      ENV["SMTP_PORT"] = "not-a-port"
      expect { described_class.smtp_settings }.not_to raise_error
      expect(described_class.smtp_settings[:port]).to eq(587)
    end

    it "resolves an undecryptable secret to nil instead of raising" do
      setting = Setting.create!(singleton_guard: true, email_backend: "resend")
      allow(setting).to receive(:resend_api_key).and_raise(ActiveRecord::Encryption::Errors::Decryption)
      allow(Setting).to receive(:instance).and_return(setting)
      expect { described_class.resend_api_key }.not_to raise_error
      expect(described_class.resend_api_key).to be_nil
    end
  end

  describe "integration credentials" do
    it "resolves a provider's credentials from the Setting" do
      Setting.create!(singleton_guard: true, garmin_enabled: true, garmin_client_id: "cid", garmin_client_secret: "csec")
      creds = described_class.integration(:garmin)
      expect(creds.enabled).to be(true)
      expect(creds.client_id).to eq("cid")
      expect(creds.client_secret).to eq("csec")
      expect(Integrations.enabled?(:garmin)).to be(true)
    end

    it "lets ENV win over the stored value and reports it pinned" do
      Setting.create!(singleton_guard: true, garmin_client_id: "db")
      ENV["GARMIN_CLIENT_ID"] = "env"
      expect(described_class.integration(:garmin).client_id).to eq("env")
      expect(described_class.integration_env_pinned?(:garmin)).to be(true)
    end
  end

  describe "shade configuration" do
    it "is disabled by default" do
      expect(described_class.shade_enabled?).to be(false)
      expect(described_class.shade_api_key).to be_nil
    end

    it "enables once the toggle is on and a key is stored" do
      Setting.create!(singleton_guard: true, shade_enabled: true, shade_api_key: "sk_live_db")
      expect(described_class.shade_api_key).to eq("sk_live_db")
      expect(described_class.shade_enabled?).to be(true)
    end

    it "stays off when the toggle is on but no key is set" do
      Setting.create!(singleton_guard: true, shade_enabled: true)
      expect(described_class.shade_enabled?).to be(false)
    end

    it "stays off when a key is stored but the toggle is off" do
      Setting.create!(singleton_guard: true, shade_enabled: false, shade_api_key: "sk_live_db")
      expect(described_class.shade_enabled?).to be(false)
    end

    it "lets ENV win over the stored value and reports it pinned" do
      Setting.create!(singleton_guard: true, shade_enabled: true, shade_api_key: "sk_live_db")
      ENV["SHADE_ENABLED"] = "true"
      ENV["SHADE_API_KEY"] = "sk_live_env"
      expect(described_class.shade_api_key).to eq("sk_live_env")
      expect(described_class.shade_enabled?).to be(true)
      expect(described_class.shade_env_pinned?).to be(true)
    end

    it "lets SHADE_ENABLED=false force shade off regardless of a stored key" do
      Setting.create!(singleton_guard: true, shade_enabled: true, shade_api_key: "sk_live_db")
      ENV["SHADE_ENABLED"] = "false"
      expect(described_class.shade_enabled?).to be(false)
      expect(described_class.shade_env_pinned?).to be(true)
    end
  end
end
