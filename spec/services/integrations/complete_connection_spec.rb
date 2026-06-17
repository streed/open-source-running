require "rails_helper"

RSpec.describe Integrations::CompleteConnection do
  let(:user) { create(:user) }

  def auth(uid: "garmin-user-1", token: "at", refresh: "rt", expires_at: 1.hour.from_now.to_i)
    OmniAuth::AuthHash.new(
      "uid" => uid,
      "credentials" => { "token" => token, "refresh_token" => refresh, "expires_at" => expires_at, "scope" => "ACTIVITY_EXPORT" }
    )
  end

  it "creates a connection and enqueues a backfill" do
    expect do
      result = described_class.call(user: user, provider: "garmin", auth: auth)
      expect(result).to be_success
      connection = result.value!
      expect(connection.external_user_id).to eq("garmin-user-1")
      expect(connection.access_token).to eq("at")
      expect(connection).to be_connected
    end.to change(user.provider_connections, :count).by(1)
      .and have_enqueued_job(Integrations::BackfillJob)
  end

  it "updates an existing connection on reconnect" do
    user.provider_connections.create!(provider: "garmin", external_user_id: "old", access_token: "old")
    expect do
      described_class.call(user: user, provider: "garmin", auth: auth(uid: "new", token: "fresh"))
    end.not_to change(user.provider_connections, :count)
    connection = user.provider_connections.find_by(provider: "garmin")
    expect(connection.external_user_id).to eq("new")
    expect(connection.access_token).to eq("fresh")
  end

  it "fails without a uid" do
    expect(described_class.call(user: user, provider: "garmin", auth: auth(uid: "")).failure).to eq(:missing_uid)
  end

  it "fails for an unknown provider" do
    expect(described_class.call(user: user, provider: "polar", auth: auth).failure).to eq(:unknown_provider)
  end

  # audit D-2: refuse to link an external account already connected to someone else
  # rather than hijacking it.
  it "fails with :already_linked when another user owns the external account" do
    create(:user).provider_connections.create!(provider: "garmin", external_user_id: "taken", status: :connected)

    expect do
      result = described_class.call(user: user, provider: "garmin", auth: auth(uid: "taken"))
      expect(result.failure).to eq(:already_linked)
    end.not_to change(user.provider_connections, :count)
  end
end
