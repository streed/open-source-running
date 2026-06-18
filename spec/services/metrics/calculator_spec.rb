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

    it "counts steady motion under 1 Hz GPS quantisation as moving, not stopped" do
      # A runner moving steadily, but the GPS only refreshes position every other
      # second: each still second reads ~0 m/s and each refresh reads double speed.
      # Thresholding the RAW per-segment speed calls ~half of it stopped (the real
      # 2h11m trail run that reported 1h20m moving); the smoothed speed restores the
      # true ~2 m/s so virtually all of it counts as moving.
      t0 = Time.utc(2024, 6, 1, 12, 0, 0)
      dlat = 4.0 / 111_320.0 # ~4 m advance per refresh, every 2nd second
      points = (0...120).map { |i| point(45.0 + (i / 2) * dlat, -122.0, t0 + i) }
      result = described_class.call(track_of(points), activity_type: "run").value!

      # Raw-speed thresholding would yield ~0.5 here; smoothing gives ~1.0.
      expect(result.moving_time_seconds).to be >= 0.9 * result.elapsed_time_seconds
    end

    it "never emits an absurd pace for a near-stationary fix" do
      # Move, stand still amid sub-metre GPS drift, then move again. The drift
      # smooths to a tiny speed whose 1000/speed would explode (a stop once produced
      # 2.5e19 s/km); gating the pace stream on moving? caps it at the threshold pace
      # and leaves a gap in the chart instead of a wild spike.
      t0 = Time.utc(2024, 6, 1, 12, 0, 0)
      rng = Random.new(42)
      step = 3.0 / 111_320.0
      pos = 45.0
      points = (0...90).map do |i|
        moving = i < 30 || i >= 60
        pos += moving ? step : rng.rand(-1.0..1.0) / 111_320.0 # ±1 m drift while stopped
        point(pos, -122.0, t0 + i)
      end
      paces = described_class.call(track_of(points), activity_type: "run").value!.streams["pace_s_per_km"]

      slowest = (1000.0 / ActivityType.for("run").moving_threshold_mps).ceil
      expect(paces.compact.max).to be <= slowest
      expect(paces).to include(nil) # the stopped stretch is a gap, not a fake pace
    end
  end

  describe "accuracy under elevation/sampling noise" do
    # A straight, constant-pace track with a configurable elevation/HR series.
    def synthetic(elev:, n: 600, dt: 1, speed: 3.0, type: "run", hr: nil)
      t0 = Time.utc(2024, 6, 1, 12, 0, 0)
      points = (0...n).map do |i|
        Gpx::Point.new(lat: 45.0 + (speed * dt * i) / 111_320.0, lng: -122.0,
                       elevation: elev.call(i), time: t0 + (i * dt), heart_rate: hr&.call(i), cadence: nil)
      end
      Gpx::ParsedTrack.new(points: points, name: nil, description: nil, activity_type: type, started_at: t0)
    end

    it "does not let elevation noise inflate calories or grade-adjusted pace on flat ground" do
      rng = Random.new(20_240_601)
      noise = Array.new(600) { rng.rand(-0.8..0.8) }
      clean = described_class.call(synthetic(elev: ->(_i) { 50.0 }), activity_type: "run", weight_kg: 70).value!
      noisy = described_class.call(synthetic(elev: ->(i) { 50.0 + noise[i] }), activity_type: "run", weight_kg: 70).value!

      # Differentiating the SMOOTHED elevation keeps the noisy-flat estimate close
      # to the clean-flat one; differentiating raw elevation inflated it ~50%+.
      expect(noisy.calories).to be_within(0.25 * clean.calories).of(clean.calories)
      # Flat ground => grade-adjusted pace ≈ real pace.
      expect(noisy.gap_seconds_per_km).to be_within(40).of(noisy.splits["km"].first["pace_s_per_unit"])
    end

    it "makes per-split elevation gain and loss sum to the activity total" do
      rng = Random.new(7)
      elev = ->(i) { 50.0 + (i * 0.03) + rng.rand(-0.6..0.6) } # ~30 m net climb over the track
      result = described_class.call(synthetic(elev: elev, n: 1000), activity_type: "run", weight_kg: 70).value!

      split_gain = result.splits["km"].sum { |s| s["elevation_gain_m"] }
      split_loss = result.splits["km"].sum { |s| s["elevation_loss_m"] }
      # One continuous deadband pass attributed per split reconciles the per-split
      # totals with the activity total (to within per-split rounding), instead of
      # the old shortfall from resetting the reference at every km boundary.
      expect(split_gain).to be_within(0.3).of(result.elevation_gain_meters)
      expect(split_loss).to be_within(0.3).of(result.elevation_loss_meters)
      result.splits["km"].each { |s| expect(s["elevation_gain_m"]).to be <= result.elevation_gain_meters + 0.1 }
    end

    it "does not drop a gentle climb that stays under the deadband within each split" do
      # ~1.6 m of climb per km — below the 2.5 m deadband — so an independent
      # per-split pass would report ~0 gain on every km even though the route as a
      # whole clearly climbs. The continuous pass attributes it instead of losing it.
      result = described_class.call(synthetic(elev: ->(i) { 50.0 + (i * 0.004) }, n: 2500),
                                    activity_type: "run", weight_kg: 70).value!

      split_gain = result.splits["km"].sum { |s| s["elevation_gain_m"] }
      expect(result.elevation_gain_meters).to be > 5
      expect(split_gain).to be_within(0.3).of(result.elevation_gain_meters)
    end

    it "excludes sub-zone-1 heart rate from zone time and relative effort" do
      track = synthetic(elev: ->(_i) { 50.0 }, n: 120, hr: ->(_i) { 80 }) # 80 < 0.5*190 Z1 floor
      result = described_class.call(track, activity_type: "run", max_heart_rate: 190).value!

      expect(result.hr_zone_seconds.sum).to eq(0)
      expect(result.relative_effort).to eq(0)
    end

    it "time-weights average heart rate so uneven sampling does not skew it" do
      t0 = Time.utc(2024, 6, 1, 12, 0, 0)
      mk = ->(i, sec, bpm) { Gpx::Point.new(lat: 45.0 + (i * 0.0001), lng: -122.0, elevation: 50.0, time: t0 + sec, heart_rate: bpm, cadence: nil) }
      points = [ mk.call(0, 0, 100), mk.call(1, 600, 100), mk.call(2, 601, 180), mk.call(3, 602, 180), mk.call(4, 603, 180) ]
      track = Gpx::ParsedTrack.new(points: points, name: nil, description: nil, activity_type: "run", started_at: t0)

      # Point mean would be 148; nearly all TIME is spent at 100, so the
      # time-weighted average is ~100.
      expect(described_class.call(track, activity_type: "run").value!.average_heart_rate).to eq(100)
    end

    it "reports consistent elevation gain whether the route is sampled densely or sparsely" do
      # Same physical hill (climb 40 m then descend over ~2 km), same noise
      # amplitude, recorded at 1 Hz and at ~1/5 Hz. Distance-based smoothing keeps
      # both near the true 40 m; a point-based window would smooth 5x more ground
      # on the dense track and diverge.
      hill = ->(d) { 50.0 + (d <= 1000.0 ? 40.0 * d / 1000.0 : 40.0 * (2000.0 - d) / 1000.0) }
      build = lambda do |dt, seed|
        rng = Random.new(seed)
        n = (2000.0 / (3.0 * dt)).to_i + 1
        pts = (0...n).map do |i|
          d = 3.0 * dt * i
          Gpx::Point.new(lat: 45.0 + (d / 111_320.0), lng: -122.0,
                         elevation: hill.call(d) + rng.rand(-0.8..0.8),
                         time: Time.utc(2024, 6, 1, 12) + (i * dt), heart_rate: nil, cadence: nil)
        end
        Gpx::ParsedTrack.new(points: pts, name: nil, description: nil, activity_type: "run", started_at: nil)
      end

      dense = described_class.call(build.call(1, 11), activity_type: "run", weight_kg: 70).value!
      sparse = described_class.call(build.call(5, 12), activity_type: "run", weight_kg: 70).value!

      expect(dense.elevation_gain_meters).to be_within(12).of(40)
      expect(sparse.elevation_gain_meters).to be_within(12).of(40)
      expect(dense.elevation_gain_meters).to be_within(12).of(sparse.elevation_gain_meters)
    end
  end
end
