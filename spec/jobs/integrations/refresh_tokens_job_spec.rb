require "rails_helper"

RSpec.describe Integrations::RefreshTokensJob do
  it "refreshes only connections that are about to expire" do
    user = create(:user)
    due = user.provider_connections.create!(provider: "garmin", external_user_id: "g", token_expires_at: 2.minutes.from_now)
    user.provider_connections.create!(provider: "suunto", external_user_id: "s", token_expires_at: 2.hours.from_now)

    expect(Integrations::RefreshToken).to receive(:call).with(due)
    described_class.perform_now
  end
end
