require "rails_helper"

RSpec.describe Settings::Apply do
  let(:setting) { Setting.new(singleton_guard: true) }

  it "writes branding and the open access mode" do
    result = described_class.call(
      setting: setting,
      attributes: { app_name: "Trailhead", app_tagline: "Run in the shade" },
      access_mode: "open"
    )

    expect(result).to be_success
    expect(setting).to be_persisted
    expect(setting.app_name).to eq("Trailhead")
    expect(setting.app_tagline).to eq("Run in the shade")
    expect(setting.multi_user).to be(true)
    expect(setting.registration_enabled).to be(true)
  end

  it "maps the solo and closed access modes" do
    described_class.call(setting: setting, attributes: {}, access_mode: "solo")
    expect(setting.multi_user).to be(false)
    expect(setting.registration_enabled).to be(true)

    described_class.call(setting: setting, attributes: {}, access_mode: "closed")
    expect(setting.multi_user).to be(true)
    expect(setting.registration_enabled).to be(false)
  end

  it "leaves the access mode untouched when it's unknown or missing" do
    setting.multi_user = true
    setting.registration_enabled = false

    described_class.call(setting: setting, attributes: {}, access_mode: nil)

    expect(setting.multi_user).to be(true)
    expect(setting.registration_enabled).to be(false)
  end

  it "never overwrites an ENV-pinned value" do
    allow(AppConfig).to receive(:env_locked?).and_call_original
    allow(AppConfig).to receive(:env_locked?).with(:app_name).and_return(true)

    described_class.call(setting: setting, attributes: { app_name: "Ignored" }, access_mode: "open")

    expect(setting.app_name).to be_nil
  end

  context "when email is enabled" do
    before { allow(AppConfig).to receive(:email_enabled?).and_return(true) }

    it "applies the email-confirmation toggle" do
      described_class.call(setting: setting, attributes: { require_email_confirmation: "1" }, access_mode: "open")
      expect(setting.require_email_confirmation).to be(true)
    end
  end

  context "when email is disabled" do
    before { allow(AppConfig).to receive(:email_enabled?).and_return(false) }

    it "leaves email confirmation untouched" do
      described_class.call(setting: setting, attributes: { require_email_confirmation: "1" }, access_mode: "open")
      expect(setting.require_email_confirmation).to be_nil
    end
  end
end
