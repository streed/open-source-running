require "rails_helper"

RSpec.describe ShadeAnalysisJob do
  it "delegates to Shade::Analyze" do
    activity = create(:activity, :with_gpx, user: create(:user))
    expect(Shade::Analyze).to receive(:call).with(activity)
    described_class.perform_now(activity.id)
  end

  it "is a no-op for a missing activity" do
    expect(Shade::Analyze).not_to receive(:call)
    expect { described_class.perform_now(-1) }.not_to raise_error
  end

  it "marks the analysis failed (not stranded at pending) if the run crashes" do
    activity = create(:activity, :with_gpx, user: create(:user))
    create(:shade_analysis, activity: activity, status: :pending)
    allow(Shade::Analyze).to receive(:call).and_raise(StandardError, "boom")

    expect { described_class.perform_now(activity.id) }.to raise_error(StandardError)

    # Otherwise the activity page would poll for the pending row forever.
    expect(activity.shade_analysis.reload).to be_failed
  end

  it "retries transient upstream errors instead of permanently failing" do
    activity = create(:activity, :with_gpx, user: create(:user))
    create(:shade_analysis, activity: activity, status: :pending)
    allow(Shade::Analyze).to receive(:call).and_raise(Shade::Client::ServerError, "503")

    expect { described_class.perform_now(activity.id) }
      .to have_enqueued_job(ShadeAnalysisJob).with(activity.id)

    # Left pending across the backoff so the page keeps showing "analyzing".
    expect(activity.shade_analysis.reload).to be_pending
  end
end
