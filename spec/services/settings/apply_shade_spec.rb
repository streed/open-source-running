require "rails_helper"

RSpec.describe Settings::ApplyShade do
  let(:setting) { Setting.new(singleton_guard: true) }

  it "stores the toggle and API key" do
    result = described_class.call(setting: setting, attributes: { shade_enabled: "1", shade_api_key: "sk_live_abc" })

    expect(result).to be_success
    expect(setting.shade_enabled).to be(true)
    expect(setting.shade_api_key).to eq("sk_live_abc")
  end

  it "leaves a blank API key untouched (write-only)" do
    setting.update!(shade_api_key: "sk_live_keep")

    described_class.call(setting: setting, attributes: { shade_enabled: "1", shade_api_key: "" })

    expect(setting.reload.shade_api_key).to eq("sk_live_keep")
  end

  it "is a no-op when shade is pinned via ENV" do
    allow(AppConfig).to receive(:shade_env_pinned?).and_return(true)

    described_class.call(setting: setting, attributes: { shade_enabled: "1", shade_api_key: "sk_live_abc" })

    expect(setting.shade_api_key).to be_nil
    expect(setting).not_to be_persisted
  end
end
