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

    it "stores the terrain shadow grid as a gzipped attachment" do
      grid = { "bounds" => [ -122.0, 45.0, -121.9, 45.1 ], "nx" => 2, "ny" => 2,
               "n_azimuths" => 4, "horizons" => Array.new(4) { [ 5, 5, 5, 5 ] } }
      allow(client).to receive(:render).and_return(payload.merge("shadow_grid" => grid))

      sa = described_class.call(activity, client: client).value!.reload

      expect(sa.shadow_grid).to be_attached
      expect(sa).to be_shadow_overlay_ready
      restored = JSON.parse(ActiveSupport::Gzip.decompress(sa.shadow_grid.download))
      expect(restored["nx"]).to eq(2)
    end

    it "still succeeds when the response has no shadow grid" do
      sa = described_class.call(activity, client: client).value!.reload

      expect(sa).to be_processed
      expect(sa.shadow_grid).not_to be_attached
    end

    it "marks the analysis failed on a permanent API error" do
      allow(client).to receive(:render).and_raise(Shade::Client::AuthError, "bad key")

      result = described_class.call(activity, client: client)

      expect(result).to be_failure
      expect(result.failure).to eq([ :auth, "bad key" ])
      expect(activity.reload.shade_analysis).to be_failed
    end

    it "lets a transient API error propagate for the job to retry, leaving no failure recorded" do
      allow(client).to receive(:render).and_raise(Shade::Client::ServerError, "503")

      expect { described_class.call(activity, client: client) }
        .to raise_error(Shade::Client::ServerError)
      # The row is left untouched (not marked failed/skipped) so a retry can resume it.
      expect(activity.reload.shade_analysis).to be_nil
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
