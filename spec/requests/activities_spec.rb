require "rails_helper"

RSpec.describe "Activities", type: :request do
  let(:user) { create(:user, weight_kg: 70) }

  before { sign_in user }

  def gpx_upload
    Rack::Test::UploadedFile.new(Rails.root.join("spec/fixtures/files/sample_run.gpx"), "application/gpx+xml")
  end

  describe "GET /activities" do
    it "lists only the current user's activities" do
      create(:activity, :processed, user: user, title: "My Run")
      create(:activity, :processed, user: create(:user), title: "Someone Else Run")

      get activities_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("My Run")
      expect(response.body).not_to include("Someone Else Run")
    end
  end

  describe "POST /activities" do
    it "creates an activity and enqueues parsing" do
      expect do
        post activities_path, params: { activity: { activity_type: "run", gpx_file: gpx_upload } }
      end.to change(Activity, :count).by(1).and have_enqueued_job(ParseActivityJob)

      expect(response).to redirect_to(Activity.last)
      expect(Activity.last.gpx_file).to be_attached
    end
  end

  describe "GET /activities/:id" do
    it "shows a processed activity with its stats" do
      activity = create(:activity, :with_gpx, user: user)
      Activities::ImportGpx.call(activity)

      get activity_path(activity)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Distance")
      expect(response.body).to include("Splits")
    end

    it "shows the start time in the activity's own time zone" do
      activity = create(:activity, :with_gpx, user: user)
      Activities::ImportGpx.call(activity)
      # 02:30 UTC is 21:30 the previous day in New York (UTC-5 in January).
      activity.update!(started_at: Time.utc(2026, 1, 15, 2, 30), time_zone: "America/New_York")

      get activity_path(activity)

      expect(response.body).to include("January 14, 2026 at 21:30")
      expect(response.body).not_to include("at 02:30")
    end

    it "renders the animated shadow overlay when the terrain grid is available" do
      activity = create(:activity, :with_gpx, user: user)
      Activities::ImportGpx.call(activity)
      create(:shade_analysis, :with_grid, activity: activity)

      get activity_path(activity)

      expect(response.body).to include('data-controller="shade-overlay"')
      expect(response.body).to include('data-shade-overlay-target="scrubber"')
    end

    it "falls back to the static route map when there is no terrain grid" do
      activity = create(:activity, :with_gpx, user: user)
      Activities::ImportGpx.call(activity)
      create(:shade_analysis, activity: activity) # processed, but no shadow_grid attached

      get activity_path(activity)

      expect(response.body).to include('data-controller="map"')
      expect(response.body).not_to include("shade-overlay")
    end

    it "keeps polling while shade analysis is still in flight after parsing" do
      allow(Shade).to receive(:enabled?).and_return(true)
      activity = create(:activity, :with_gpx, user: user)
      Activities::ImportGpx.call(activity) # processed, with a stream
      create(:shade_analysis, activity: activity, status: :pending)

      get activity_path(activity)

      expect(response.body).to include('http-equiv="refresh"') # auto-refresh until shadows land
      expect(response.body).to include("Shade analysis")       # the in-flight step is shown
      expect(response.body).not_to include("shade-overlay")    # the shadow overlay waits for the grid
    end

    it "stops polling once the shade analysis has finished" do
      allow(Shade).to receive(:enabled?).and_return(true)
      activity = create(:activity, :with_gpx, user: user)
      Activities::ImportGpx.call(activity)
      create(:shade_analysis, activity: activity, status: :processed)

      get activity_path(activity)

      expect(response.body).not_to include('http-equiv="refresh"')
    end

    it "does not poll a processed activity that has no shade run queued" do
      # e.g. processed before shade was enabled — no analysis row, none coming.
      allow(Shade).to receive(:enabled?).and_return(true)
      activity = create(:activity, :with_gpx, user: user)
      Activities::ImportGpx.call(activity)

      get activity_path(activity)

      expect(activity.shade_analysis).to be_nil
      expect(response.body).not_to include('http-equiv="refresh"')
    end

    it "labels splits and charts in the profile's units (metric)" do
      user.update!(unit_preference: "metric")
      activity = create(:activity, :with_gpx, user: user)
      Activities::ImportGpx.call(activity)

      get activity_path(activity)

      expect(response.body).to include("Elev (m)")        # splits column header
      expect(response.body).to include("Elevation (m)")   # chart title
      expect(response.body).to include("Pace (/km)")
    end

    it "labels splits and charts in the profile's units (imperial)" do
      user.update!(unit_preference: "imperial")
      activity = create(:activity, :with_gpx, user: user)
      Activities::ImportGpx.call(activity)

      get activity_path(activity)

      expect(response.body).to include("Elev (ft)")
      expect(response.body).to include("Elevation (ft)")
      expect(response.body).to include("Pace (/mi)")
      expect(response.body).not_to include("Elevation (m)")
    end

    it "addresses activities by non-sequential public_id, not the integer primary key" do
      activity = create(:activity, :processed, user: user)

      expect(activity_path(activity)).to eq("/activities/#{activity.public_id}")

      # The sequential integer id is not a usable handle — enumeration is blocked.
      get "/activities/#{activity.id}"
      expect(response).to have_http_status(:not_found)
    end

    it "previews the hidden start/end on the owner's own map when hiding is on" do
      user.update!(mask_shared_routes: true, privacy_zone_radius_meters: 100)
      activity = create(:activity, :with_gpx, user: user)
      Activities::ImportGpx.call(activity)

      get activity_path(activity)

      expect(response.body).to include("data-map-hidden-geojson-value")
      expect(response.body).to include("hidden when you share this activity")
    end

    it "previews the hidden start/end on the animated shadow overlay too" do
      user.update!(mask_shared_routes: true, privacy_zone_radius_meters: 100)
      activity = create(:activity, :with_gpx, user: user)
      Activities::ImportGpx.call(activity)
      create(:shade_analysis, :with_grid, activity: activity)

      get activity_path(activity)

      expect(response.body).to include('data-controller="shade-overlay"')
      expect(response.body).to include("data-shade-overlay-hidden-geojson-value")
      expect(response.body).to include("hidden when you share this activity")
    end

    it "omits the hidden-route overlay when hiding is off" do
      user.update!(mask_shared_routes: false)
      activity = create(:activity, :with_gpx, user: user)
      Activities::ImportGpx.call(activity)

      get activity_path(activity)

      expect(response.body).not_to include("data-map-hidden-geojson-value")
      expect(response.body).not_to include("hidden when you share this activity")
    end

    it "returns 404 for another user's activity" do
      other = create(:activity, :processed, user: create(:user))
      get activity_path(other)
      expect(response).to have_http_status(:not_found)
    end

    it "blocks editing another user's activity" do
      other = create(:activity, :processed, user: create(:user))
      get edit_activity_path(other)
      expect(response).to have_http_status(:not_found)
    end

    it "blocks updating another user's activity" do
      other = create(:activity, :processed, user: create(:user), title: "Original")
      patch activity_path(other), params: { activity: { title: "Hijack" } }
      expect(response).to have_http_status(:not_found)
      expect(other.reload.title).to eq("Original")
    end

    it "blocks deleting another user's activity" do
      other = create(:activity, :processed, user: create(:user))
      expect { delete activity_path(other) }.not_to change(Activity, :count)
      expect(response).to have_http_status(:not_found)
    end
  end

  describe "GET /activities/:id/shadow_grid" do
    it "serves the stored terrain grid as JSON" do
      activity = create(:activity, :processed, user: user)
      create(:shade_analysis, :with_grid, activity: activity)

      get shadow_grid_activity_path(activity)

      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq("application/json")
      expect(JSON.parse(response.body)["nx"]).to eq(2)
    end

    it "returns 404 when no grid is attached" do
      activity = create(:activity, :processed, user: user)
      create(:shade_analysis, activity: activity)

      get shadow_grid_activity_path(activity)

      expect(response).to have_http_status(:not_found)
    end

    it "does not expose another user's grid" do
      other = create(:activity, :processed, user: create(:user))
      create(:shade_analysis, :with_grid, activity: other)

      get shadow_grid_activity_path(other)

      expect(response).to have_http_status(:not_found)
    end
  end

  describe "PATCH /activities/:id" do
    it "updates editable fields" do
      activity = create(:activity, :processed, user: user)
      patch activity_path(activity), params: { activity: { title: "Renamed Run" } }
      expect(activity.reload.title).to eq("Renamed Run")
    end
  end

  describe "DELETE /activities/:id" do
    it "deletes the activity" do
      activity = create(:activity, :processed, user: user)
      expect { delete activity_path(activity) }.to change(Activity, :count).by(-1)
    end
  end

  describe "POST /activities/:id/reprocess" do
    it "re-enqueues parsing for a finished activity and resets it to pending" do
      activity = create(:activity, :processed, :with_gpx, user: user)
      expect { post reprocess_activity_path(activity) }.to have_enqueued_job(ParseActivityJob).with(activity.id)
      expect(activity.reload).to be_pending
    end

    it "does not pile up duplicate jobs while already pending/processing (audit MEDIUM-5)" do
      activity = create(:activity, :with_gpx, user: user, status: :processing)
      expect { post reprocess_activity_path(activity) }.not_to have_enqueued_job(ParseActivityJob)
      expect(response).to redirect_to(activity)
    end

    it "does not re-enqueue while a shade re-analysis is still in flight" do
      activity = create(:activity, :processed, :with_gpx, user: user)
      create(:shade_analysis, activity: activity, status: :pending)

      expect { post reprocess_activity_path(activity) }.not_to have_enqueued_job(ParseActivityJob)
      expect(response).to redirect_to(activity)
    end

    it "re-runs shade analysis end-to-end when shade is enabled" do
      allow(Shade).to receive(:enabled?).and_return(true)
      activity = create(:activity, :processed, :with_gpx, user: user)

      expect {
        perform_enqueued_jobs(only: ParseActivityJob) { post reprocess_activity_path(activity) }
      }.to have_enqueued_job(ShadeAnalysisJob).with(activity.id)
    end
  end

  context "when signed out" do
    before { sign_out user }

    it "redirects to sign in" do
      get activities_path
      expect(response).to redirect_to(new_user_session_path)
    end
  end
end
