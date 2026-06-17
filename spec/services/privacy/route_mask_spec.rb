require "rails_helper"

RSpec.describe Privacy::RouteMask do
  # ~0.1 km per step north → ~5 km total.
  let(:line) { (0..50).map { |i| [ 45.0 + (i * 0.0009), -122.0 ] } }

  it "trims points within the radius of the start and end" do
    masked = described_class.call(line, radius_meters: 1000)

    expect(masked.size).to be < line.size
    expect(masked.first).not_to eq(line.first)
    expect(masked.last).not_to eq(line.last)
    # Everything kept is at least ~1 km from both ends.
    expect(Metrics::Formulas.haversine_distance(*line.first, *masked.first)).to be > 1000
    expect(Metrics::Formulas.haversine_distance(*line.last, *masked.last)).to be > 1000
  end

  it "is a no-op when the radius is zero" do
    expect(described_class.call(line, radius_meters: 0)).to eq(line)
  end

  it "hides the whole route when it never leaves a zone" do
    loop_route = [ [ 45.0, -122.0 ], [ 45.001, -122.0 ], [ 45.0, -122.0 ] ]
    expect(described_class.call(loop_route, radius_meters: 1000)).to eq([])
  end

  describe ".split" do
    it "partitions the route into hidden start, visible middle, and hidden end" do
      split = described_class.split(line, radius_meters: 1000)

      expect(split.visible).to eq(described_class.call(line, radius_meters: 1000))
      expect(split.hidden_start.first).to eq(line.first)
      expect(split.hidden_end.last).to eq(line.last)
      # Boundary points are shared so the pieces draw as one continuous line.
      expect(split.hidden_start.last).to eq(split.visible.first)
      expect(split.hidden_end.first).to eq(split.visible.last)
      # Reassembled, the pieces cover the whole route.
      expect((split.hidden_start + split.visible + split.hidden_end).uniq.size).to eq(line.size)
    end

    it "marks nothing hidden when the radius is zero" do
      split = described_class.split(line, radius_meters: 0)

      expect(split.visible).to eq(line)
      expect(split.hidden_start).to be_empty
      expect(split.hidden_end).to be_empty
    end

    it "treats the whole route as hidden when it never leaves a zone" do
      loop_route = [ [ 45.0, -122.0 ], [ 45.001, -122.0 ], [ 45.0, -122.0 ] ]
      split = described_class.split(loop_route, radius_meters: 1000)

      expect(split.hidden_start).to eq(loop_route)
      expect(split.visible).to be_empty
      expect(split.hidden_end).to be_empty
    end
  end
end
