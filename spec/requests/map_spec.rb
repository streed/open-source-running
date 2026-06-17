require "rails_helper"

RSpec.describe "Map", type: :request do
  let(:user) { create(:user) }

  before { complete_setup! }

  it "requires authentication" do
    get map_path
    expect(response).to redirect_to(new_user_session_path)
  end

  context "when signed in" do
    before { sign_in user }

    it "renders the map with the container wired to the start-map controller" do
      activity = create(:activity, :processed, user: user)
      activity.create_activity_stream!(
        point_count: 2,
        data: { "lat" => [ 45.0, 45.01 ], "lng" => [ -122.0, -122.01 ] }
      )

      get map_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('data-controller="start-map"')
      expect(response.body).to include("data-start-map-markers-value")
      # The pin's payload carries the link to the activity it represents.
      expect(response.body).to include(activity_path(activity))
    end

    it "shows the truncation notice when the result is truncated" do
      result = Routes::StartPoints::Result.new(
        markers: [ Routes::StartPoints::Marker.new(param: "abc123", title: "Morning run", lat: 45.0, lng: -122.0) ],
        bounds: [ [ 45.0, -122.0 ], [ 45.0, -122.0 ] ],
        truncated: true
      )
      allow(Routes::StartPoints).to receive(:call).and_return(Dry::Monads::Result::Success.new(result))

      get map_path

      expect(response.body).to include("older ones are omitted")
    end

    it "shows an empty state when the user has no activity starts" do
      get map_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("No activity starts to map yet")
      expect(response.body).not_to include('data-controller="start-map"')
    end
  end
end
