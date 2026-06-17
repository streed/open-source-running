require "rails_helper"

RSpec.describe ProviderConnection do
  let(:user) { create(:user) }

  it "requires an external_user_id and a unique provider per user" do
    user.provider_connections.create!(provider: "garmin", external_user_id: "g1")
    dup = user.provider_connections.build(provider: "garmin", external_user_id: "g2")
    expect(dup).not_to be_valid

    no_uid = user.provider_connections.build(provider: "suunto")
    expect(no_uid).not_to be_valid
    expect(no_uid.errors[:external_user_id]).to be_present
  end

  it "stores tokens encrypted at rest" do
    connection = user.provider_connections.create!(provider: "garmin", external_user_id: "g1", access_token: "plain-secret")
    ciphertext = described_class.connection.select_value(
      "SELECT access_token FROM provider_connections WHERE id = #{connection.id}"
    )
    expect(ciphertext).not_to include("plain-secret")
    expect(connection.reload.access_token).to eq("plain-secret")
  end

  describe "token expiry helpers and scope" do
    it "knows when a token is expired or expiring soon" do
      fresh = build(:provider_connection_values, token_expires_at: 1.hour.from_now)
      soon = build(:provider_connection_values, token_expires_at: 2.minutes.from_now)
      gone = build(:provider_connection_values, token_expires_at: 1.minute.ago)

      expect(fresh.expiring_soon?).to be(false)
      expect(soon.expiring_soon?).to be(true)
      expect(gone.expired?).to be(true)
    end

    it "selects connected connections needing a refresh" do
      due = user.provider_connections.create!(provider: "garmin", external_user_id: "g", token_expires_at: 2.minutes.from_now)
      user.provider_connections.create!(provider: "suunto", external_user_id: "s", token_expires_at: 1.hour.from_now)

      expect(described_class.needing_refresh).to contain_exactly(due)
    end
  end

  it "labels itself from the provider registry" do
    expect(build(:provider_connection_values, provider: "garmin").label).to eq("Garmin Connect")
  end
end
