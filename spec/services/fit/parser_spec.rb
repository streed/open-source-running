require "rails_helper"

RSpec.describe Fit::Parser do
  # FIT decoding itself is fit4ruby's job; here we verify our mapping of its
  # records/sessions onto Gpx value objects, so we stub the decode.
  def record(fields)
    double("record").tap { |r| allow(r).to receive(:get) { |key| fields[key] } }
  end

  let(:activity) do
    records = [
      record("position_lat" => 40.0, "position_long" => -105.0, "enhanced_altitude" => 1600.0,
             "timestamp" => Time.utc(2024, 6, 1, 12, 0, 0), "heart_rate" => 150, "cadence" => 85),
      record("position_lat" => 40.001, "position_long" => -105.001, "altitude" => 1602.0,
             "timestamp" => Time.utc(2024, 6, 1, 12, 0, 5), "heart_rate" => 152, "cadence" => 86)
    ]
    session = record("sport" => "running")
    double("activity", records: records, sessions: [ session ])
  end

  before { allow(Fit4Ruby).to receive(:read).and_return(activity) }

  it "maps FIT records onto a Gpx::ParsedTrack" do
    track = described_class.call("FITBYTES").value!

    expect(track.points.size).to eq(2)
    expect(track.activity_type).to eq("running")
    first = track.points.first
    expect(first.lat).to eq(40.0)
    expect(first.elevation).to eq(1600.0)
    expect(first.heart_rate).to eq(150)
    expect(first.cadence).to eq(85)
    expect(first.time).to eq(Time.utc(2024, 6, 1, 12, 0, 0))
  end

  it "fails on empty input without invoking the decoder" do
    expect(described_class.call("").failure).to eq(:empty_file)
  end

  it "wraps fit4ruby decode errors as a Failure" do
    allow(Fit4Ruby).to receive(:read).and_raise(Fit4Ruby::Error, "bad fit")
    expect(described_class.call("FITBYTES").failure).to eq([ :invalid_fit, "bad fit" ])
  end
end
