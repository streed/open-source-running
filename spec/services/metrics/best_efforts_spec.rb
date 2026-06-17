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
end
