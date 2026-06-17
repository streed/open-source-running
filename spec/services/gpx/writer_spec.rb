require "rails_helper"

RSpec.describe Gpx::Writer do
  let(:start) { Time.utc(2024, 6, 1, 12, 0, 0) }
  let(:track) do
    Gpx::ParsedTrack.new(
      points: [
        Gpx::Point.new(lat: 40.0, lng: -105.0, elevation: 1600.0, time: start, heart_rate: 150, cadence: 88),
        Gpx::Point.new(lat: 40.001, lng: -105.001, elevation: 1602.5, time: start + 5, heart_rate: 152, cadence: 89)
      ],
      name: "Lunch Run", description: nil, activity_type: "running", started_at: start
    )
  end

  it "round-trips back through Gpx::Parser preserving the series" do
    parsed = Gpx::Parser.call(described_class.call(track)).value!

    expect(parsed.points.size).to eq(2)
    expect(parsed.name).to eq("Lunch Run")
    expect(parsed.activity_type).to eq("running")
    first = parsed.points.first
    expect(first.lat).to eq(40.0)
    expect(first.elevation).to eq(1600.0)
    expect(first.heart_rate).to eq(150)
    expect(first.cadence).to eq(88)
    expect(first.time).to eq(start)
  end

  it "emits per-point <time> so shade analysis can run" do
    expect(described_class.call(track)).to include("<time>2024-06-01T12:00:00.000Z</time>")
  end

  it "preserves sub-second timestamp precision through normalization" do
    sub = Gpx::ParsedTrack.new(
      points: [
        Gpx::Point.new(lat: 40.0, lng: -105.0, elevation: 1600.0, time: start + 0.25, heart_rate: nil, cadence: nil),
        Gpx::Point.new(lat: 40.001, lng: -105.0, elevation: 1600.0, time: start + 0.75, heart_rate: nil, cadence: nil)
      ],
      name: nil, description: nil, activity_type: "run", started_at: start + 0.25
    )
    gpx = described_class.call(sub)
    expect(gpx).to include("12:00:00.250Z").and include("12:00:00.750Z")

    parsed = Gpx::Parser.call(gpx).value!
    expect((parsed.points[1].time - parsed.points[0].time)).to be_within(0.001).of(0.5)
  end
end
