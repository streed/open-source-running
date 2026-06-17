require "rails_helper"

RSpec.describe "SharedActivities", type: :request do
  let(:user) { create(:user, privacy_zone_radius_meters: 100) }

  # Ensure the instance looks "set up" (a user exists) so the first-run setup
  # wizard doesn't intercept these unauthenticated requests.
  before { user }

  def processed_activity(title: "Shared Run")
    activity = create(:activity, :with_gpx, user: user, title: title)
    Activities::ImportGpx.call(activity)
    activity.reload
  end

  it "shows a shared activity to anyone with the token (no login)" do
    activity = processed_activity
    activity.share!

    get shared_activity_path(activity.share_token)

    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Shared Run")
    expect(response.body).to include("hidden") # privacy note on the trimmed map
  end

  it "never ships the hidden start/end coordinates to a public viewer" do
    activity = processed_activity # default user: masking on at a 100 m radius
    activity.share!

    stream = activity.activity_stream
    full = stream.line_geojson.dig("geometry", "coordinates")
    visible = stream.masked_line_geojson(100).dig("geometry", "coordinates")
    hidden_pairs = full - visible # [lng, lat] points the mask trims from each end
    expect(hidden_pairs).not_to be_empty # sanity: trimming actually happened

    get shared_activity_path(activity.share_token)

    expect(response).to have_http_status(:ok)
    # The owner-only preview overlay must never reach the public page.
    expect(response.body).not_to include("data-map-hidden-geojson-value")
    # None of the trimmed coordinate pairs appear anywhere in the public payload.
    hidden_pairs.each { |pair| expect(response.body).not_to include(pair.to_json) }
  end

  it "shows the full route with no privacy note when hiding is turned off" do
    user.update!(mask_shared_routes: false)
    activity = processed_activity
    activity.share!

    get shared_activity_path(activity.share_token)

    expect(response).to have_http_status(:ok)
    expect(response.body).not_to include("hidden for the owner's privacy")
  end

  it "404s for an unknown token" do
    get shared_activity_path("does-not-exist")
    expect(response).to have_http_status(:not_found)
  end

  it "404s for an unprocessed activity even if a token exists" do
    activity = create(:activity, user: user, status: :pending)
    activity.share!
    get shared_activity_path(activity.share_token)
    expect(response).to have_http_status(:not_found)
  end

  it "stops resolving once sharing is turned off" do
    activity = processed_activity
    token = activity.share!
    activity.unshare!

    get shared_activity_path(token)
    expect(response).to have_http_status(:not_found)
  end
end
