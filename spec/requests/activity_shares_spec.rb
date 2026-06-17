require "rails_helper"

RSpec.describe "ActivityShares", type: :request do
  let(:user) { create(:user) }
  let(:activity) { create(:activity, :processed, user: user) }

  before { sign_in user }

  it "creates a share link for the owner" do
    expect { post activity_share_path(activity) }.to change { activity.reload.shared? }.from(false).to(true)
    expect(response).to redirect_to(activity)
  end

  it "removes a share link" do
    activity.share!
    expect { delete activity_share_path(activity) }.to change { activity.reload.shared? }.from(true).to(false)
  end

  it "won't let a user share someone else's activity" do
    other = create(:activity, :processed, user: create(:user))
    expect { post activity_share_path(other) }.not_to change { other.reload.shared? }
    expect(response).to have_http_status(:not_found)
  end
end
