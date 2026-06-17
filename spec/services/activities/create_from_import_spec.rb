require "rails_helper"

RSpec.describe Activities::CreateFromImport do
  let(:user) { create(:user) }
  let(:gpx) { File.read(Rails.root.join("spec/fixtures/files/sample_run.gpx")) }
  let(:tcx) { File.read(Rails.root.join("spec/fixtures/files/sample_run.tcx")) }

  it "creates a deduped, tagged activity from GPX and enqueues parsing" do
    expect do
      result = described_class.call(user: user, data: gpx, format: :gpx, provider: "strava", external_id: "111")
      expect(result).to be_success
      activity = result.value!
      expect(activity.provider).to eq("strava")
      expect(activity.external_id).to eq("111")
      expect(activity.activity_type).to eq("run")
      expect(activity.gpx_file).to be_attached
    end.to change(user.activities, :count).by(1).and have_enqueued_job(ParseActivityJob)
  end

  it "normalizes a TCX source to a canonical GPX with timestamps" do
    result = described_class.call(user: user, data: tcx, format: :tcx, provider: "strava",
                                  external_id: "222", activity_type: "Run", title: "Tempo")
    activity = result.value!
    expect(activity.title).to eq("Tempo")
    expect(activity.gpx_file.download).to include("<time>")
  end

  it "refuses a duplicate (user, provider, external_id)" do
    described_class.call(user: user, data: gpx, format: :gpx, provider: "strava", external_id: "111")
    result = described_class.call(user: user, data: gpx, format: :gpx, provider: "strava", external_id: "111")
    expect(result.failure).to eq(:duplicate)
  end

  it "rejects an unsupported format" do
    expect(described_class.call(user: user, data: "x", format: :csv, provider: "strava", external_id: "1").failure)
      .to eq(:unsupported_format)
  end

  it "propagates a parser failure" do
    result = described_class.call(user: user, data: "<gpx></gpx>", format: :gpx, provider: "strava", external_id: "9")
    expect(result).to be_failure
    expect(result.failure).to eq(:no_track_points)
  end

  # audit hardening: untrusted import title/description are length-capped so a
  # hostile file can't store an unbounded blob.
  it "truncates an over-long imported title" do
    result = described_class.call(
      user: user, data: gpx, format: :gpx, provider: "strava", external_id: "777",
      title: "x" * 1000
    )
    expect(result.value!.title.length).to be <= Activities::CreateFromImport::MAX_TITLE_LENGTH
  end
end
