require "rails_helper"

RSpec.describe Metrics::BestEfforts do
  let(:track) { Gpx::Parser.call(File.read(Rails.root.join("spec/fixtures/files/sample_run.gpx"))).value! }

  it "finds efforts up to the activity's distance and no further" do
    names = described_class.new(track.points).call.map { |e| e["distance_name"] }
    expect(names).to include("400 m", "1 km")        # ~1 km activity
    expect(names).not_to include("5 km", "Marathon") # too long to qualify
  end

  it "reports a plausible 1 km time" do
    one_k = described_class.new(track.points).call.find { |e| e["distance_meters"] == 1000 }
    expect(one_k["elapsed_time_seconds"]).to be_within(15).of(300)
  end

  it "returns nothing without per-point timestamps" do
    route = Gpx::Parser.call(File.read(Rails.root.join("spec/fixtures/files/route_without_time.gpx"))).value!
    expect(described_class.new(route.points).call).to be_empty
  end

  it "drops a GPS teleport instead of fabricating an impossibly fast effort" do
    t0 = Time.utc(2024, 6, 1, 12, 0, 0)
    points = Array.new(600) do |i|
      Gpx::Point.new(lat: 45.0 + (3.34 * i) / 111_320.0, lng: -122.0, elevation: 50.0,
                     time: t0 + i, heart_rate: nil, cadence: nil)
    end
    # A single fix teleports ~5 km away for one second, then snaps back.
    points[300] = Gpx::Point.new(lat: 45.0 + ((3.34 * 300) + 5000) / 111_320.0, lng: -122.0,
                                 elevation: 50.0, time: t0 + 300, heart_rate: nil, cadence: nil)

    one_k = described_class.new(points, max_speed: 7.0).call.find { |e| e["distance_meters"] == 1000 }
    expect(one_k).to be_present
    expect(one_k["elapsed_time_seconds"]).to be > 250 # ~300 s of real running, not a 1-2 s teleport artifact
  end
end
