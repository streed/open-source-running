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
end
