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
  end
end
