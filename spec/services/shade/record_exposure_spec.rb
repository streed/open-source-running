require "rails_helper"

RSpec.describe Shade::RecordExposure do
  let(:user) { create(:user) }
  let(:activity) { create(:activity, :processed, user: user) }

  it "stores sun/shade second totals on the shade analysis" do
    create(:activity_stream, activity: activity, data: {
      "lat" => [ 45.0, 45.001, 45.002 ],
      "lng" => [ -122.0, -122.001, -122.002 ],
      "time_s" => [ 0, 60, 120 ]
    })
    shade = create(:shade_analysis, activity: activity, sun_seconds: nil, shade_seconds: nil)

    result = described_class.call(activity.reload)

    expect(result).to be_success
    expect(shade.reload.sun_seconds).to eq(90.0)
    expect(shade.reload.shade_seconds).to eq(30.0)
  end

  it "returns the underlying failure and writes nothing when there is no stream" do
    shade = create(:shade_analysis, activity: activity, sun_seconds: nil, shade_seconds: nil)

    result = described_class.call(activity.reload)

    expect(result).to be_failure
    expect(result.failure).to eq(:no_stream)
    expect(shade.reload.sun_seconds).to be_nil
  end
end
