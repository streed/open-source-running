require "rails_helper"

RSpec.describe Gpx::Parser do
  def fixture(name)
    File.read(Rails.root.join("spec/fixtures/files", name))
  end

  describe ".call" do
    it "parses points, metadata, timestamps and extensions" do
      result = described_class.call(fixture("sample_run.gpx"), filename: "sample_run.gpx")

      expect(result).to be_success
      track = result.value!
      expect(track.points.size).to eq(11)
      expect(track.name).to eq("Morning Run")
      expect(track.activity_type).to eq("running")
      expect(track).to be_timestamped
      expect(track.started_at).to eq(Time.utc(2024, 6, 1, 13, 0, 0))

      first = track.points.first
      expect(first.lat).to be_within(1e-6).of(45.5200)
      expect(first.lng).to be_within(1e-6).of(-122.6800)
      expect(first.elevation).to eq(50.0)
      expect(first.heart_rate).to eq(130)
      expect(first.cadence).to eq(86)
      expect(track.points.last.heart_rate).to eq(165)
    end

    it "parses routes without timestamps" do
      track = described_class.call(fixture("route_without_time.gpx")).value!

      expect(track.points.size).to eq(4)
      expect(track).not_to be_timestamped
      expect(track.started_at).to be_nil
    end

    it "accepts an IO as well as a string" do
      io = File.open(Rails.root.join("spec/fixtures/files/sample_run.gpx"))
      expect(described_class.call(io)).to be_success
    end

    it "fails on empty input" do
      expect(described_class.call("").failure).to eq(:empty_file)
    end

    it "fails on non-XML input" do
      expect(described_class.call("definitely not xml").failure).to eq(:invalid_xml)
    end

    it "fails when there are no track points" do
      gpx = %(<?xml version="1.0"?><gpx xmlns="http://www.topografix.com/GPX/1/1"><trk><name>x</name></trk></gpx>)
      expect(described_class.call(gpx).failure).to eq(:no_track_points)
    end

    # audit MEDIUM-4: bound worst-case synchronous metric computation by rejecting
    # pathologically point-dense files rather than parsing them all.
    it "rejects a file with more track points than the cap" do
      stub_const("#{described_class}::MAX_POINTS", 5)
      expect(described_class.call(fixture("sample_run.gpx")).failure).to eq(:too_many_points)
    end
  end
end
