require "rails_helper"

RSpec.describe Metrics::Calculator do
  let(:track) do
    Gpx::Parser.call(File.read(Rails.root.join("spec/fixtures/files/sample_run.gpx"))).value!
  end

  it "fails with too few points" do
    single = Gpx::ParsedTrack.new(points: [ track.points.first ], name: nil, description: nil,
                                  activity_type: "run", started_at: nil)
    expect(described_class.call(single).failure).to eq(:insufficient_points)
  end

  describe "for a run" do
    subject(:result) { described_class.call(track, activity_type: "run", weight_kg: 70).value! }

    it "computes distance, time, and speed" do
      expect(result.distance_meters).to be_within(10).of(1001)
      expect(result.elapsed_time_seconds).to eq(300)
      expect(result.moving_time_seconds).to eq(300)
      expect(result.average_speed_mps).to be_within(0.05).of(3.34)
    end

    it "computes elevation gain/loss with smoothing" do
      expect(result.elevation_gain_meters).to be > 0
      expect(result.elevation_loss_meters).to be > 0
    end

    it "doubles single-leg cadence to both-feet spm" do
      expect(result.average_cadence).to be_within(2).of(177)
    end

    it "applies grade-adjusted pace and computes calories with the running model" do
      expect(result.gap_seconds_per_km).to be_present
      expect(result.calorie_model).to eq("minetti_run")
      expect(result.calories).to be_between(40, 120)
    end

    it "builds per-km and per-mile splits and downsampled streams" do
      expect(result.splits["km"]).to be_present
      expect(result.splits["mi"]).to be_present
      expect(result.streams.keys).to include("distance_m", "elevation_m", "heart_rate")
      expect(result.point_count).to eq(11)
    end
  end

  describe "type-awareness" do
    it "does not compute GAP or double cadence for rides, and uses the cycling model" do
      ride = described_class.call(track, activity_type: "ride", weight_kg: 70).value!
      expect(ride.gap_seconds_per_km).to be_nil
      expect(ride.average_cadence).to eq(88) # RPM, not doubled
      expect(ride.calorie_model).to eq("cycling")
    end

    it "uses the walking energy model for walks" do
      walk = described_class.call(track, activity_type: "walk", weight_kg: 70).value!
      expect(walk.calorie_model).to eq("minetti_walk")
    end

    it "hides calories for e-bikes" do
      ebike = described_class.call(track, activity_type: "e_bike_ride", weight_kg: 70).value!
      expect(ebike.calories).to be_nil
      expect(ebike.calorie_model).to be_nil
    end

    it "omits calories when body weight is unknown" do
      run = described_class.call(track, activity_type: "run", weight_kg: nil).value!
      expect(run.calories).to be_nil
    end
  end

  describe "heart-rate zones & relative effort" do
    subject(:result) { described_class.call(track, activity_type: "run", max_heart_rate: 185).value! }

    it "computes seconds in each of the 5 zones" do
      expect(result.hr_zone_seconds).to be_an(Array)
      expect(result.hr_zone_seconds.size).to eq(5)
      expect(result.hr_zone_seconds.sum).to be > 0
    end

    it "computes a positive relative effort" do
      expect(result.relative_effort).to be > 0
    end

    it "has no zones or effort without HR data" do
      no_hr = Gpx::Parser.call(File.read(Rails.root.join("spec/fixtures/files/route_without_time.gpx"))).value!
      r = described_class.call(no_hr, activity_type: "run", max_heart_rate: 185).value!
      expect(r.hr_zone_seconds).to be_nil
      expect(r.relative_effort).to be_nil
    end
  end

  describe "data-quality guards" do
    def point(lat, lng, time, ele: 50.0)
      Gpx::Point.new(lat: lat, lng: lng, elevation: ele, time: time, heart_rate: nil, cadence: nil)
    end

    def track_of(points)
      Gpx::ParsedTrack.new(points: points, name: nil, description: nil,
                           activity_type: "run", started_at: points.find(&:time)&.time)
    end

    it "anchors the time stream on the first timestamped point" do
      t0 = Time.utc(2024, 6, 1, 12, 0, 0)
      points = [ point(45.5200, -122.68, nil), point(45.5209, -122.68, t0), point(45.5218, -122.68, t0 + 30) ]
      result = described_class.call(track_of(points), activity_type: "run").value!
      expect(result.streams["time_s"].compact).not_to be_empty
      expect(result.streams["time_s"].last).to eq(30)
    end

    it "drops teleport distance between points sharing a timestamp" do
      t0 = Time.utc(2024, 6, 1, 12, 0, 0)
      points = [ point(45.5200, -122.68, t0), point(46.5200, -122.68, t0), point(46.5209, -122.68, t0 + 30) ]
      result = described_class.call(track_of(points), activity_type: "run").value!
      expect(result.distance_meters).to be < 1000
    end
  end
end
