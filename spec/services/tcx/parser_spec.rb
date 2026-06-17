require "rails_helper"

RSpec.describe Tcx::Parser do
  let(:tcx) { File.read(Rails.root.join("spec/fixtures/files/sample_run.tcx")) }

  it "parses trackpoints into a Gpx::ParsedTrack" do
    track = described_class.call(tcx).value!

    expect(track.points.size).to eq(11)
    first = track.points.first
    expect(first.lat).to eq(45.5200)
    expect(first.lng).to eq(-122.6800)
    expect(first.elevation).to eq(50.0)
    expect(first.heart_rate).to eq(130)
    expect(first.cadence).to eq(86) # from the RunCadence extension
    expect(first.time).to eq(Time.utc(2024, 6, 1, 13, 0, 0))
  end

  it "reads the Sport attribute as the activity type" do
    expect(described_class.call(tcx).value!.activity_type).to eq("Running")
  end

  it "fails on an empty document" do
    expect(described_class.call("").failure).to eq(:empty_file)
  end

  it "fails on input with no XML root" do
    expect(described_class.call("just plain text").failure).to eq(:invalid_xml)
  end

  it "fails when there are no trackpoints" do
    empty = '<TrainingCenterDatabase><Activities><Activity Sport="Running"></Activity></Activities></TrainingCenterDatabase>'
    expect(described_class.call(empty).failure).to eq(:no_track_points)
  end
end
