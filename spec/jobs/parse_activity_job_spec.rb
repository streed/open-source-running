require "rails_helper"

RSpec.describe ParseActivityJob do
  let(:user) { create(:user, weight_kg: 70) }

  it "imports the activity and marks it processed" do
    activity = create(:activity, :with_gpx, user: user)

    described_class.perform_now(activity.id)

    expect(activity.reload).to be_processed
    expect(activity.distance_meters).to be > 0
    expect(activity.activity_stream).to be_present
  end

  it "enqueues shade analysis when the integration is enabled" do
    allow(Shade).to receive(:enabled?).and_return(true)
    activity = create(:activity, :with_gpx, user: user)

    expect { described_class.perform_now(activity.id) }
      .to have_enqueued_job(ShadeAnalysisJob).with(activity.id)
  end

  it "marks the activity failed when there is no GPX" do
    activity = create(:activity, user: user)
    described_class.perform_now(activity.id)
    expect(activity.reload).to be_failed
  end

  it "is a no-op for a missing activity" do
    expect { described_class.perform_now(-1) }.not_to raise_error
  end
end
