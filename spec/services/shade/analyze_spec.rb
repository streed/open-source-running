require "rails_helper"

RSpec.describe Shade::Analyze do
  let(:user) { create(:user) }
  let(:activity) { create(:activity, :with_gpx, user: user) }

  describe "when the integration is disabled and no client is injected" do
    it "skips and records a skipped analysis" do
      allow(Shade).to receive(:enabled?).and_return(false)

      result = described_class.call(activity)

      expect(result).to be_failure
      expect(result.failure).to eq(:disabled)
      expect(activity.reload.shade_analysis).to be_skipped
    end
  end

  describe "with an injected client" do
    let(:payload) do
      {
        "schema_version" => "1.0",
        "summary" => {
          "point_count" => 10,
          "counts" => { "sun" => 4, "shaded" => 3, "tree" => 2, "night" => 1, "unknown" => 0 },
          "distance_m" => 1002.0,
          "dem_source" => "copernicus-glo30",
          "canopy_source" => "esa_worldcover",
          "warnings" => []
        },
        "route_geojson" => { "type" => "FeatureCollection", "features" => [] }
      }
    end
    let(:client) { instance_double(Shade::Client, render: payload) }

    it "persists a processed analysis with computed percentages" do
      result = described_class.call(activity, client: client)

      expect(result).to be_success
      sa = activity.reload.shade_analysis
      expect(sa).to be_processed
      expect(sa.point_count).to eq(10)
      expect(sa.shade_percent).to eq(60.0) # (shaded + tree + night) / 10
      expect(sa.sun_percent).to eq(40.0)
      expect(sa.counts["tree"]).to eq(2)
      expect(sa.dem_source).to eq("copernicus-glo30")
      expect(sa.route_geojson["type"]).to eq("FeatureCollection")
    end

    it "marks the analysis failed on an API error" do
      allow(client).to receive(:render).and_raise(Shade::Client::AuthError, "bad key")

      result = described_class.call(activity, client: client)

      expect(result).to be_failure
      expect(result.failure).to eq([ :auth, "bad key" ])
      expect(activity.reload.shade_analysis).to be_failed
    end

    it "skips when the GPX has no per-point timestamps" do
      route = create(:activity, user: user)
      route.gpx_file.attach(
        io: File.open(Rails.root.join("spec/fixtures/files/route_without_time.gpx")),
        filename: "no_time.gpx",
        content_type: "application/gpx+xml"
      )

      result = described_class.call(route, client: client)

      expect(result.failure).to eq(:missing_timestamps)
      expect(route.reload.shade_analysis).to be_skipped
    end
  end
end
