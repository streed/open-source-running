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

  it "enqueues shade analysis and stages a pending row when the integration is enabled" do
    allow(Shade).to receive(:enabled?).and_return(true)
    activity = create(:activity, :with_gpx, user: user)

    expect { described_class.perform_now(activity.id) }
      .to have_enqueued_job(ShadeAnalysisJob).with(activity.id)

    # A pending row lets the activity page track the queued run.
    expect(activity.shade_analysis).to be_present.and be_pending
  end

  it "resets an existing analysis to pending and re-runs shade on reprocess" do
    allow(Shade).to receive(:enabled?).and_return(true)
    activity = create(:activity, :processed, :with_gpx, user: user)
    create(:shade_analysis, activity: activity, status: :processed, shade_percent: 99.9)

    expect { described_class.perform_now(activity.id) }
      .to have_enqueued_job(ShadeAnalysisJob).with(activity.id)

    # The stale result is cleared to pending so the page polls for the fresh run
    # instead of leaving the old shadows on screen as if they were current.
    expect(activity.shade_analysis.reload).to be_pending
  end

  it "does not enqueue shade analysis when the integration is disabled" do
    allow(Shade).to receive(:enabled?).and_return(false)
    activity = create(:activity, :with_gpx, user: user)

    expect { described_class.perform_now(activity.id) }
      .not_to have_enqueued_job(ShadeAnalysisJob)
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
