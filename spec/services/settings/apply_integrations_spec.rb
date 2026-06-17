require "rails_helper"

RSpec.describe Settings::ApplyIntegrations do
  let(:setting) { Setting.new(singleton_guard: true) }

  it "writes a provider's OAuth credentials" do
    result = described_class.call(setting: setting, provider: "garmin",
                                  attributes: { enabled: "1", client_id: "cid", client_secret: "csec" })

    expect(result).to be_success
    setting.reload
    expect(setting.garmin_enabled).to be(true)
    expect(setting.garmin_client_id).to eq("cid")
    expect(setting.garmin_client_secret).to eq("csec")
  end

  it "keeps an existing client secret when blank (write-only)" do
    setting.update!(garmin_client_secret: "existing")
    described_class.call(setting: setting, provider: "garmin",
                         attributes: { enabled: "1", client_id: "cid", client_secret: "" })
    expect(setting.reload.garmin_client_secret).to eq("existing")
  end

  it "writes the Suunto subscription key" do
    described_class.call(setting: setting, provider: "suunto",
                         attributes: { enabled: "1", client_id: "cid", client_secret: "csec", subscription_key: "sub" })
    expect(setting.reload.suunto_subscription_key).to eq("sub")
  end

  it "is a no-op when the provider is pinned via ENV" do
    allow(AppConfig).to receive(:integration_env_pinned?).and_call_original
    allow(AppConfig).to receive(:integration_env_pinned?).with("garmin").and_return(true)

    described_class.call(setting: setting, provider: "garmin", attributes: { enabled: "1", client_id: "cid" })

    expect(setting.garmin_client_id).to be_nil
  end
end
