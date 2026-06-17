require "rails_helper"

RSpec.describe Stats::Summary do
  let(:user) { create(:user) }

  it "totals distance, time, and elevation across processed activities" do
    create(:activity, :processed, user: user, started_at: Time.current,
                                  distance_meters: 5000, moving_time_seconds: 1500, elevation_gain_meters: 50)
    create(:activity, :processed, user: user, started_at: Time.current,
                                  distance_meters: 3000, moving_time_seconds: 900, elevation_gain_meters: 30)

    totals = described_class.new(user).all_time

    expect(totals.count).to eq(2)
    expect(totals.distance_meters).to eq(8000)
    expect(totals.moving_time_seconds).to eq(2400)
    expect(totals.elevation_gain_meters).to eq(80)
  end

  it "ignores unprocessed activities and other users" do
    create(:activity, user: user, status: :pending, started_at: Time.current)
    create(:activity, :processed, user: create(:user), started_at: Time.current, distance_meters: 1000)

    expect(described_class.new(user).all_time.count).to eq(0)
  end

  it "returns a 12-week distance series" do
    expect(described_class.new(user).weekly_distances.size).to eq(12)
  end

  it "buckets weekly distances by the user's local week, not the UTC week" do
    Time.use_zone("America/New_York") do
      travel_to Time.zone.local(2024, 6, 15, 12) do
        # Sun Jun 9 23:30 in New York == Mon Jun 10 03:30 UTC. In the runner's
        # local calendar this is still the week of Mon Jun 3; a UTC bucket would
        # push it into the week of Mon Jun 10.
        create(:activity, :processed, user: user,
                                      started_at: Time.zone.local(2024, 6, 9, 23, 30), distance_meters: 5000)

        weeks = described_class.new(user).weekly_distances
        with_distance = weeks.select { |w| w[:distance_meters].positive? }

        expect(with_distance.size).to eq(1)
        expect(with_distance.first[:week]).to eq(Date.new(2024, 6, 3))
        expect(with_distance.first[:distance_meters]).to eq(5000.0)
      end
    end
  end

  describe "shade exposure aggregates" do
    it "totals sun and shade seconds across analyzed activities" do
      a = create(:activity, :processed, user: user, started_at: Time.utc(2024, 6, 1, 14))
      create(:shade_analysis, activity: a, sun_seconds: 600.0, shade_seconds: 300.0)
      b = create(:activity, :processed, user: user, started_at: Time.utc(2024, 6, 2, 14))
      create(:shade_analysis, activity: b, sun_seconds: 100.0, shade_seconds: 100.0)

      totals = described_class.new(user).shade_totals

      expect(totals.sun_seconds).to eq(700.0)
      expect(totals.shade_seconds).to eq(400.0)
      expect(totals.total_seconds).to eq(1100.0)
      expect(totals.sun_percent).to eq(63.6)
    end

    it "excludes activities without a processed shade analysis" do
      a = create(:activity, :processed, user: user, started_at: Time.utc(2024, 6, 1, 14))
      create(:shade_analysis, activity: a, status: :skipped, sun_seconds: nil, shade_seconds: nil)

      expect(described_class.new(user).shade_totals.any?).to be(false)
    end

    it "treats a processed analysis with no recorded seconds as zero" do
      # Shade::Analyze marks the analysis processed even when exposure can't be
      # derived (no stream), leaving sun_seconds/shade_seconds nil.
      a = create(:activity, :processed, user: user, started_at: Time.utc(2024, 6, 1, 14))
      create(:shade_analysis, activity: a, sun_seconds: nil, shade_seconds: nil)

      stats = described_class.new(user)

      expect(stats.shade_totals.any?).to be(false)
      expect(stats.shade_by_hour.sum(&:total_seconds)).to eq(0.0)
    end

    it "buckets sun exposure by local hour of day using each activity's time zone" do
      # 02:00 UTC is 16:00 in Hawaii (UTC-10, no DST).
      a = create(:activity, :processed, user: user, started_at: Time.utc(2024, 6, 1, 2), time_zone: "Hawaii")
      create(:shade_analysis, activity: a, sun_seconds: 600.0, shade_seconds: 120.0)

      by_hour = described_class.new(user).shade_by_hour

      expect(by_hour.size).to eq(24)
      expect(by_hour[16].sun_seconds).to eq(600.0)
      expect(by_hour[16].shade_seconds).to eq(120.0)
      expect((0..23).reject { |i| i == 16 }.sum { |i| by_hour[i].total_seconds }).to eq(0.0)
    end
  end
end
