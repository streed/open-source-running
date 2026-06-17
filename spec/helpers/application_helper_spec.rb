require "rails_helper"

RSpec.describe ApplicationHelper, type: :helper do
  describe "#heatmap_data_attributes" do
    it "wires the heatmap controller and serializes routes/bounds as valid JSON" do
      heatmap = Routes::Heatmap::Result.new(
        routes: [ [ [ 45.0, -122.0 ], [ 45.01, -122.01 ] ] ],
        bounds: [ [ 45.0, -122.01 ], [ 45.01, -122.0 ] ],
        activity_count: 1,
        point_count: 2,
        truncated: false
      )

      attrs = helper.heatmap_data_attributes(heatmap)

      expect(attrs[:controller]).to eq("heatmap")
      expect(JSON.parse(attrs[:heatmap_routes_value])).to eq([ [ [ 45.0, -122.0 ], [ 45.01, -122.01 ] ] ])
      expect(JSON.parse(attrs[:heatmap_bounds_value])).to eq([ [ 45.0, -122.01 ], [ 45.01, -122.0 ] ])
    end
  end
end
