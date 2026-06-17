require "rails_helper"

RSpec.describe Integrations::Suunto do
  subject(:adapter) { described_class.new("suunto") }

  describe "#webhook_events" do
    it "extracts the username and workout id" do
      request = double(params: { "username" => "sue", "workoutid" => "abc" })
      expect(adapter.webhook_events(request)).to eq(
        [ { external_user_id: "sue", external_id: "abc", download_ref: nil } ]
      )
    end

    it "returns nothing when the payload is incomplete" do
      expect(adapter.webhook_events(double(params: { "username" => "sue" }))).to eq([])
    end
  end

  describe "#fetch_activity" do
    it "exports the workout as GPX with the subscription key header" do
      allow(Integrations).to receive(:settings).with(:suunto).and_return(double(subscription_key: "sub-key"))
      token = double("token")
      expect(token).to receive(:get).with(
        "https://cloudapi.suunto.com/v2/workout/exportGpx/abc",
        headers: { "Ocp-Apim-Subscription-Key" => "sub-key" }
      ).and_return(double(body: "<gpx/>"))

      download = adapter.fetch_activity(nil, "abc", token: token)
      expect(download.format).to eq(:gpx)
      expect(download.data).to eq("<gpx/>")
    end
  end
end
