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

    it "previews the hidden start/end on the owner's own map when hiding is on" do
      user.update!(mask_shared_routes: true, privacy_zone_radius_meters: 100)
      activity = create(:activity, :with_gpx, user: user)
      Activities::ImportGpx.call(activity)

      get activity_path(activity)

      expect(response.body).to include("data-map-hidden-geojson-value")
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
    it "re-enqueues parsing" do
      activity = create(:activity, :with_gpx, user: user)
      expect { post reprocess_activity_path(activity) }.to have_enqueued_job(ParseActivityJob).with(activity.id)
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
