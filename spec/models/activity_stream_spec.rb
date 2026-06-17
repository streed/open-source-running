require "rails_helper"

RSpec.describe ActivityStream do
  let(:activity) { create(:activity, :processed, user: create(:user)) }
  let(:lats) { (0..50).map { |i| 45.0 + (i * 0.0009) } }
  let(:stream) do
    activity.create_activity_stream!(data: { "lat" => lats, "lng" => Array.new(51, -122.0) }, point_count: 51)
  end

  it "builds a full LineString from its coordinates" do
    expect(stream.line_geojson.dig("geometry", "coordinates").size).to eq(51)
  end

  it "trims the start/end for a masked LineString" do
    masked = stream.masked_line_geojson(1000)
    expect(masked.dig("geometry", "coordinates").size).to be < 51
  end

  it "returns the full route when masking is disabled" do
    expect(stream.masked_line_geojson(0).dig("geometry", "coordinates").size).to eq(51)
  end

  it "returns nil when masking would leave too little to draw" do
    short = activity.create_activity_stream!(data: { "lat" => [ 45.0, 45.001 ], "lng" => [ -122.0, -122.0 ] }, point_count: 2)
    expect(short.masked_line_geojson(1000)).to be_nil
  end

  describe "#hidden_segments_geojson" do
    it "returns a MultiLineString of the hidden start/end flagged hidden" do
      hidden = stream.hidden_segments_geojson(1000)

      expect(hidden.dig("geometry", "type")).to eq("MultiLineString")
      expect(hidden.dig("properties", "hidden")).to be(true)
      expect(hidden.dig("geometry", "coordinates").size).to eq(2) # start + end pieces
      # GeoJSON is [lng, lat]; the very first hidden point is the route start.
      expect(hidden.dig("geometry", "coordinates").first.first).to eq([ -122.0, lats.first ])
    end

    it "is nil when nothing is hidden (radius zero)" do
      expect(stream.hidden_segments_geojson(0)).to be_nil
    end

    it "returns a single hidden segment when the whole route sits inside a zone" do
      loop_stream = activity.create_activity_stream!(
        data: { "lat" => [ 45.0, 45.001, 45.0 ], "lng" => [ -122.0, -122.0, -122.0 ] }, point_count: 3
      )
      hidden = loop_stream.hidden_segments_geojson(1000)

      expect(hidden.dig("geometry", "coordinates").size).to eq(1)
      expect(hidden.dig("properties", "hidden")).to be(true)
    end
  end

  # audit MEDIUM-7: feeds public split trimming so the masked start/end region's
  # per-split data isn't published.
  describe "#masked_distance_bounds" do
    it "reports the distance hidden at each end of the route" do
      hidden_start, hidden_end = stream.masked_distance_bounds(1000)

      expect(hidden_start).to be > 0
      expect(hidden_end).to be > 0
      expect(hidden_start).to be_within(300).of(1000) # ~1 km trimmed off a straight track
    end

    it "is [0, 0] when masking is off" do
      expect(stream.masked_distance_bounds(0)).to eq([ 0, 0 ])
    end
  end
end
