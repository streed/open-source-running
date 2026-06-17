require "rails_helper"

RSpec.describe Integrations::Garmin do
  subject(:adapter) { described_class.new("garmin") }

  describe "#webhook_events" do
    it "extracts user id, activity id, and the pull callback URL" do
      body = {
        "activityFiles" => [
          { "userId" => "u1", "activityId" => 555, "callbackURL" => "https://apis.garmin.com/file?id=1", "fileType" => "FIT" }
        ]
      }.to_json
      request = double(body: StringIO.new(body))

      expect(adapter.webhook_events(request)).to eq(
        [ { external_user_id: "u1", external_id: "555", download_ref: "https://apis.garmin.com/file?id=1" } ]
      )
    end

    it "ignores entries with no callback URL" do
      request = double(body: StringIO.new({ "activityFiles" => [ { "userId" => "u1" } ] }.to_json))
      expect(adapter.webhook_events(request)).to eq([])
    end
  end

  describe "#fetch_activity" do
    it "pulls the FIT file from the callback URL" do
      token = double("token")
      expect(token).to receive(:get).with("https://apis.garmin.com/file?id=1").and_return(double(body: "FITBYTES"))

      download = adapter.fetch_activity(nil, "555", download_ref: "https://apis.garmin.com/file?id=1", token: token)
      expect(download.format).to eq(:fit)
      expect(download.data).to eq("FITBYTES")
    end

    it "raises without a callback URL" do
      expect { adapter.fetch_activity(nil, "555", token: double) }.to raise_error(Integrations::Adapter::Error)
    end

    it "refuses to fetch a URL that isn't on a Garmin host (SSRF guard)" do
      expect do
        adapter.fetch_activity(nil, "555", download_ref: "https://169.254.169.254/latest/meta", token: double)
      end.to raise_error(Integrations::Adapter::Error, /off-Garmin/)
    end

    it "rejects look-alike hosts" do
      expect do
        adapter.fetch_activity(nil, "555", download_ref: "https://garmin.com.evil.test/x", token: double)
      end.to raise_error(Integrations::Adapter::Error)
    end
  end
end
