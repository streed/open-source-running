require "rails_helper"

RSpec.describe Shade::Exposure do
  let(:user) { create(:user) }
  let(:activity) { create(:activity, :processed, user: user) }

  # Three points tracing the same path as the :shade_analysis factory's route,
  # one minute apart. The shade route is sun for the first half, shaded for the
  # second, so the join should land the middle point on the boundary.
  def build_stream(time_s:)
    create(:activity_stream, activity: activity, data: {
      "lat" => [ 45.0, 45.001, 45.002 ],
      "lng" => [ -122.0, -122.001, -122.002 ],
      "time_s" => time_s
    })
  end

  describe "a processed activity with a stream and shade segments" do
    before do
      build_stream(time_s: [ 0, 60, 120 ])
      create(:shade_analysis, activity: activity)
      activity.reload
    end

    it "classifies each stream point by distance along the shade route" do
      result = described_class.call(activity)

      expect(result).to be_success
      expect(result.value!.class_by_index).to eq(%w[sun sun shaded])
    end

    it "splits elapsed time between sun and shade at the boundary" do
      exposure = described_class.call(activity).value!

      expect(exposure.total_seconds).to eq(120.0)
      expect(exposure.sun_seconds).to eq(90.0)
      expect(exposure.shade_seconds).to eq(30.0)
      expect(exposure.sun_percent).to eq(75.0)
      expect(exposure.shade_percent).to eq(25.0)
    end

    it "zero-fills classes that never appear on the route" do
      seconds = described_class.call(activity).value!.seconds_by_class

      expect(seconds.keys).to match_array(ShadeAnalysis::CLASSIFICATIONS)
      expect(seconds["tree"]).to eq(0.0)
      expect(seconds["night"]).to eq(0.0)
    end
  end

  it "fails when no shade analysis has been processed" do
    build_stream(time_s: [ 0, 60, 120 ])

    result = described_class.call(activity.reload)

    expect(result).to be_failure
    expect(result.failure).to eq(:not_processed)
  end

  it "fails when the shade analysis is not in the processed state" do
    build_stream(time_s: [ 0, 60, 120 ])
    create(:shade_analysis, activity: activity, status: :skipped)

    expect(described_class.call(activity.reload).failure).to eq(:not_processed)
  end

  it "fails when the activity has no usable stream" do
    create(:shade_analysis, activity: activity)

    expect(described_class.call(activity.reload).failure).to eq(:no_stream)
  end

  it "attributes segments with no classification to unknown" do
    build_stream(time_s: [ 0, 60, 120 ])
    create(:shade_analysis, activity: activity, route_geojson: {
      "type" => "FeatureCollection",
      "features" => [
        { "type" => "Feature", "properties" => {},
          "geometry" => { "type" => "LineString",
                          "coordinates" => [ [ -122.0, 45.0 ], [ -122.001, 45.001 ], [ -122.002, 45.002 ] ] } }
      ]
    })

    exposure = described_class.call(activity.reload).value!

    expect(exposure.seconds_by_class["unknown"]).to eq(120.0)
    expect(exposure.class_by_index).to all(be_nil)
  end

  it "fails when the shade geometry has no segments" do
    build_stream(time_s: [ 0, 60, 120 ])
    create(:shade_analysis, activity: activity, route_geojson: { "type" => "FeatureCollection", "features" => [] })

    expect(described_class.call(activity.reload).failure).to eq(:no_geometry)
  end
end
