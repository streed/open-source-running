require "rails_helper"

RSpec.describe Activities::ImportGpx do
  let(:user) { create(:user, weight_kg: 70) }

  it "parses the GPX, computes metrics, and persists activity + stream" do
    activity = create(:activity, :with_gpx, user: user, title: nil, activity_type: "run")

    result = described_class.call(activity)

    expect(result).to be_success
    activity.reload
    expect(activity).to be_processed
    expect(activity.title).to eq("Morning Run")          # pulled from GPX <name>
    expect(activity.distance_meters).to be_within(10).of(1001)
    expect(activity.moving_time_seconds).to eq(300)
    expect(activity.average_cadence).to be_within(2).of(177)
    expect(activity.calories).to be_present
    expect(activity.calorie_model).to eq("minetti_run")
    expect(activity.splits["km"]).to be_present

    expect(activity.activity_stream).to be_present
    expect(activity.activity_stream.point_count).to eq(11)
    expect(activity.activity_stream.series(:elevation_m).size).to eq(11)
  end

  it "fails when no GPX is attached" do
    activity = create(:activity, user: user)
    expect(described_class.call(activity).failure).to eq(:no_gpx_attached)
  end

  it "normalizes the activity type from the GPX when not set" do
    activity = create(:activity, :with_gpx, user: user, activity_type: "running")
    described_class.call(activity)
    expect(activity.reload.activity_type).to eq("run")
  end

  it "records best efforts for foot sports" do
    activity = create(:activity, :with_gpx, user: user, activity_type: "run")
    described_class.call(activity)
    expect(activity.best_efforts.for_distance(1000)).to exist
  end

  it "does not record best efforts for rides" do
    activity = create(:activity, :with_gpx, user: user, activity_type: "ride")
    described_class.call(activity)
    expect(activity.best_efforts).to be_empty
  end
end
