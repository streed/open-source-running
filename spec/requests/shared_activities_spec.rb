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

  it "shows the start time in the activity's own time zone, even to an anonymous viewer" do
    activity = processed_activity
    # 02:30 UTC is 21:30 the previous day in New York (UTC-5 in January).
    activity.update!(started_at: Time.utc(2026, 1, 15, 2, 30), time_zone: "America/New_York")
    activity.share!

    get shared_activity_path(activity.share_token)

    expect(response).to have_http_status(:ok)
    expect(response.body).to include("January 14, 2026 at 21:30")
    expect(response.body).not_to include("at 02:30")
  end

  it "stays reachable for a signed-in visitor who hasn't finished onboarding" do
    activity = processed_activity
    activity.share!
    sign_in create(:user, :needs_onboarding)

    get shared_activity_path(activity.share_token)

    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Shared Run")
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

  # audit MEDIUM-7: the public splits table must never expose the owner's
  # per-split heart rate (sensitive biometric data).
  it "omits the heart-rate column and values from the public splits table" do
    user.update!(mask_shared_routes: false) # isolate HR suppression from split trimming
    activity = processed_activity
    activity.update!(splits: { "km" => [ {
      "distance_m" => 1000, "index" => 1, "pace_s_per_unit" => 300, "gap_s_per_unit" => 300,
      "elevation_gain_m" => 5, "elevation_loss_m" => 5, "avg_heart_rate" => 152, "is_fastest" => true
    } ] })
    activity.share!

    get shared_activity_path(activity.share_token)

    expect(response.body).to include("Splits")      # the table renders
    expect(response.body).not_to include("HR</th>") # but with no HR column header
    expect(response.body).not_to include(">152<")   # and no HR value cell
  end
end
