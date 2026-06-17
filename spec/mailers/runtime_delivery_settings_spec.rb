require "rails_helper"

RSpec.describe RuntimeDeliverySettings do
  # A message NOT using the test adapter, so the interceptor's test-mode guard
  # doesn't short-circuit and we exercise the production-like branch selection.
  def message
    Mail::Message.new(to: "x@example.com", from: "f@example.com", subject: "s", body: "b")
                 .tap { |m| m.delivery_method :smtp }
  end

  around do |example|
    original = Resend.api_key
    example.run
  ensure
    Resend.api_key = original
  end

  it "disables delivery when email is off" do
    allow(AppConfig).to receive(:email_enabled?).and_return(false)
    msg = message
    described_class.delivering_email(msg)
    expect(msg.perform_deliveries).to be(false)
  end

  it "selects SMTP with the resolved settings" do
    allow(AppConfig).to receive(:email_enabled?).and_return(true)
    allow(AppConfig).to receive(:email_backend).and_return("smtp")
    allow(AppConfig).to receive(:smtp_settings).and_return({ address: "smtp.example.com", port: 2525 })

    msg = message
    described_class.delivering_email(msg)

    expect(msg.delivery_method).to be_a(Mail::SMTP)
    expect(msg.delivery_method.settings[:address]).to eq("smtp.example.com")
    expect(msg.delivery_method.settings[:port]).to eq(2525)
  end

  it "selects Resend and sets the API key" do
    allow(AppConfig).to receive(:email_enabled?).and_return(true)
    allow(AppConfig).to receive(:email_backend).and_return("resend")
    allow(AppConfig).to receive(:resend_api_key).and_return("re_test")

    msg = message
    described_class.delivering_email(msg)

    expect(msg.delivery_method).to be_a(Resend::Mailer)
    expect(Resend.api_key).to eq("re_test")
  end

  it "disables delivery when enabled but no backend resolves" do
    allow(AppConfig).to receive(:email_enabled?).and_return(true)
    allow(AppConfig).to receive(:email_backend).and_return(nil)

    msg = message
    described_class.delivering_email(msg)

    expect(msg.perform_deliveries).to be(false)
  end

  it "leaves a test-adapter message untouched (no network in specs)" do
    allow(AppConfig).to receive(:email_enabled?).and_return(false)
    msg = Mail::Message.new.tap { |m| m.delivery_method :test }

    described_class.delivering_email(msg)

    expect(msg.delivery_method).to be_a(Mail::TestMailer)
    expect(msg.perform_deliveries).not_to be(false)
  end
end
