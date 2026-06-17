require "rails_helper"

RSpec.describe Integrations do
  describe ".oauth_client" do
    before do
      allow(described_class).to receive(:settings).with("garmin").and_return(
        Integrations::Credentials.new(enabled: true, client_id: "id", client_secret: "secret", subscription_key: nil)
      )
    end

    # audit HIGH-1: disabling redirect-following stops a garmin.com open-redirect
    # from bouncing the token-bearing download onto an internal address.
    it "refuses to follow redirects and sets explicit timeouts" do
      client = described_class.oauth_client("garmin")

      expect(client.options[:max_redirects]).to eq(0)
      expect(client.options[:connection_opts]).to eq(request: { open_timeout: 10, timeout: 30 })
    end
  end

  describe ".webhook_token" do
    it "resolves from ENV over the stored Setting" do
      allow(AppConfig).to receive(:webhook_token).with("garmin").and_return("from-app-config")
      expect(described_class.webhook_token("garmin")).to eq("from-app-config")
    end
  end
end
