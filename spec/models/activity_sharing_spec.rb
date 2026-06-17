require "rails_helper"

RSpec.describe Activity, "sharing" do
  let(:activity) { create(:activity, :processed, user: create(:user)) }

  it "mints a token on share! and reports shared?" do
    expect(activity.shared?).to be(false)
    token = activity.share!
    expect(token).to be_present
    expect(activity.shared?).to be(true)
  end

  it "is idempotent — re-sharing keeps the same token" do
    token = activity.share!
    expect(activity.share!).to eq(token)
  end

  it "clears the token on unshare!" do
    activity.share!
    activity.unshare!
    expect(activity.reload.share_token).to be_nil
    expect(activity.shared?).to be(false)
  end
end
