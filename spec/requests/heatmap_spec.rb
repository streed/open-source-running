require "rails_helper"

RSpec.describe "Heatmap", type: :request do
  let(:user) { create(:user) }

  before { complete_setup! }

  it "requires authentication" do
    get heatmap_path
    expect(response).to redirect_to(new_user_session_path)
  end

  context "when signed in" do
    before { sign_in user }

    it "renders the heatmap with the map container wired to the controller" do
      activity = create(:activity, :processed, user: user)
      activity.create_activity_stream!(
        point_count: 2,
        data: { "lat" => [ 45.0, 45.01 ], "lng" => [ -122.0, -122.01 ] }
      )

      get heatmap_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('data-controller="heatmap"')
      expect(response.body).to include("data-heatmap-routes-value")
    end

    it "shows the truncation notice when the result is truncated" do
      result = Routes::Heatmap::Result.new(
        routes: [ [ [ 45.0, -122.0 ], [ 45.01, -122.01 ] ] ],
        bounds: [ [ 45.0, -122.01 ], [ 45.01, -122.0 ] ],
        activity_count: 1,
        point_count: 2,
        truncated: true
      )
      allow(Routes::Heatmap).to receive(:call).and_return(Dry::Monads::Result::Success.new(result))

      get heatmap_path

      expect(response.body).to include("older activities are omitted")
    end

    it "shows an empty state when the user has no routes" do
      get heatmap_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("No routes to map yet")
      expect(response.body).not_to include('data-controller="heatmap"')
    end
  end
end
