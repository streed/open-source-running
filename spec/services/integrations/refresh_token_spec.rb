require "rails_helper"

RSpec.describe Integrations::RefreshToken do
  let(:user) { create(:user) }
  let(:connection) do
    user.provider_connections.create!(provider: "garmin", external_user_id: "g1",
                                      access_token: "old-at", refresh_token: "rt",
                                      token_expires_at: 1.minute.ago)
  end

  it "refreshes and persists the new token" do
    refreshed = double(token: "new-at", refresh_token: "new-rt", expires_at: 1.hour.from_now.to_i)
    allow_any_instance_of(OAuth2::AccessToken).to receive(:refresh!).and_return(refreshed)

    expect(described_class.call(connection)).to be_success
    expect(connection.reload.access_token).to eq("new-at")
    expect(connection.refresh_token).to eq("new-rt")
    expect(connection).to be_connected
  end

  it "fails without a refresh token" do
    connection.update!(refresh_token: nil)
    expect(described_class.call(connection).failure).to eq(:no_refresh_token)
  end

  it "marks the connection revoked when the grant is no longer valid" do
    error = OAuth2::Error.new(double(parsed: { "error" => "invalid_grant" }, body: "invalid_grant", status: 400))
    allow_any_instance_of(OAuth2::AccessToken).to receive(:refresh!).and_raise(error)

    result = described_class.call(connection)
    expect(result).to be_failure
    expect(connection.reload).to be_revoked
  end
end
