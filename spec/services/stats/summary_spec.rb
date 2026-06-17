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
end
