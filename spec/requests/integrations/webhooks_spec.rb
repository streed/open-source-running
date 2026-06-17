require "rails_helper"

RSpec.describe "Integrations::Webhooks", type: :request do
  let(:user) { create(:user) }

  it "enqueues an import for a known, enabled provider connection" do
    allow(Integrations).to receive(:enabled?).and_call_original
    allow(Integrations).to receive(:enabled?).with("garmin").and_return(true)

    adapter = instance_double(Integrations::Garmin)
    allow(Integrations).to receive(:adapter).with("garmin").and_return(adapter)
    allow(adapter).to receive(:webhook_events).and_return(
      [ { external_user_id: "u1", external_id: "555", download_ref: "https://cb" } ]
    )

    connection = user.provider_connections.create!(provider: "garmin", external_user_id: "u1", status: :connected)

    expect do
      post integration_webhook_path(provider: "garmin"), params: {}, as: :json
    end.to have_enqueued_job(Integrations::ImportActivityJob).with(connection.id, "555", "https://cb")

    expect(response).to have_http_status(:ok)
  end

  it "returns 404 when the provider is disabled" do
    post integration_webhook_path(provider: "suunto"), params: {}, as: :json
    expect(response).to have_http_status(:not_found)
  end

  it "ignores notifications for unknown users" do
    allow(Integrations).to receive(:enabled?).and_call_original
    allow(Integrations).to receive(:enabled?).with("suunto").and_return(true)
    adapter = instance_double(Integrations::Suunto)
    allow(Integrations).to receive(:adapter).with("suunto").and_return(adapter)
    allow(adapter).to receive(:webhook_events).and_return(
      [ { external_user_id: "nobody", external_id: "1", download_ref: nil } ]
    )

    expect do
      post integration_webhook_path(provider: "suunto"), params: {}, as: :json
    end.not_to have_enqueued_job(Integrations::ImportActivityJob)
    expect(response).to have_http_status(:ok)
  end

  # audit MEDIUM-2: when the operator configures a webhook secret, a ping must
  # present it (constant-time) or be rejected before any DB lookup / fetch.
  context "when a webhook secret is configured" do
    before do
      allow(Integrations).to receive(:enabled?).and_call_original
      allow(Integrations).to receive(:enabled?).with("garmin").and_return(true)
      allow(Integrations).to receive(:webhook_token).with("garmin").and_return("s3cret")
    end

    it "rejects a ping with a missing or wrong token without touching the adapter" do
      expect(Integrations).not_to receive(:adapter)

      post integration_webhook_path(provider: "garmin"), params: {}, as: :json
      expect(response).to have_http_status(:unauthorized)

      post integration_webhook_path(provider: "garmin", token: "wrong"), params: {}, as: :json
      expect(response).to have_http_status(:unauthorized)
    end

    it "accepts a ping carrying the correct token via query param or header" do
      adapter = instance_double(Integrations::Garmin)
      allow(Integrations).to receive(:adapter).with("garmin").and_return(adapter)
      allow(adapter).to receive(:webhook_events).and_return([])

      post integration_webhook_path(provider: "garmin", token: "s3cret"), params: {}, as: :json
      expect(response).to have_http_status(:ok)

      post integration_webhook_path(provider: "garmin"),
           params: {}, headers: { "X-Webhook-Token" => "s3cret" }, as: :json
      expect(response).to have_http_status(:ok)
    end
  end

  it "ignores a webhook whose external account is not in a connected state (audit D-2)" do
    allow(Integrations).to receive(:enabled?).and_call_original
    allow(Integrations).to receive(:enabled?).with("garmin").and_return(true)
    adapter = instance_double(Integrations::Garmin)
    allow(Integrations).to receive(:adapter).with("garmin").and_return(adapter)
    allow(adapter).to receive(:webhook_events).and_return(
      [ { external_user_id: "revoked-user", external_id: "9", download_ref: "https://cb" } ]
    )
    user.provider_connections.create!(provider: "garmin", external_user_id: "revoked-user", status: :revoked)

    expect do
      post integration_webhook_path(provider: "garmin"), params: {}, as: :json
    end.not_to have_enqueued_job(Integrations::ImportActivityJob)
    expect(response).to have_http_status(:ok)
  end
end
