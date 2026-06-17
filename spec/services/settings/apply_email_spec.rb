require "rails_helper"

RSpec.describe Settings::ApplyEmail do
  let(:setting) { Setting.new(singleton_guard: true) }

  it "writes backend, from address, and SMTP settings" do
    result = described_class.call(setting: setting, attributes: {
      email_backend: "smtp", mail_from: "hi@example.com", smtp_address: "smtp.example.com",
      smtp_port: "2525", smtp_user_name: "user", smtp_password: "secret",
      smtp_authentication: "login", smtp_enable_starttls: "1"
    })

    expect(result).to be_success
    setting.reload
    expect(setting.email_backend).to eq("smtp")
    expect(setting.mail_from).to eq("hi@example.com")
    expect(setting.smtp_address).to eq("smtp.example.com")
    expect(setting.smtp_port).to eq(2525)
    expect(setting.smtp_password).to eq("secret")
    expect(setting.smtp_enable_starttls).to be(true)
  end

  it "keeps an existing secret when the field is left blank (write-only)" do
    setting.update!(smtp_password: "existing")
    described_class.call(setting: setting, attributes: { email_backend: "smtp", smtp_password: "" })
    expect(setting.reload.smtp_password).to eq("existing")
  end

  it "replaces a secret when a new value is supplied" do
    setting.update!(smtp_password: "existing")
    described_class.call(setting: setting, attributes: { email_backend: "smtp", smtp_password: "rotated" })
    expect(setting.reload.smtp_password).to eq("rotated")
  end

  it "stores the password encrypted at rest" do
    described_class.call(setting: setting, attributes: { email_backend: "smtp", smtp_password: "secret" })
    raw = Setting.connection.select_value("SELECT smtp_password FROM settings WHERE id = #{setting.id}")
    expect(raw).not_to include("secret")
  end

  it "is a no-op when email is pinned via ENV" do
    allow(AppConfig).to receive(:email_env_pinned?).and_return(true)
    result = described_class.call(setting: setting, attributes: { email_backend: "smtp", smtp_address: "smtp.example.com" })
    expect(result).to be_success
    expect(setting.smtp_address).to be_nil
  end
end
