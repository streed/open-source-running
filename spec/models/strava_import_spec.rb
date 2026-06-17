require "rails_helper"

RSpec.describe StravaImport do
  let(:user) { create(:user) }

  # NB: ActiveStorage re-identifies content type from the bytes, so use real-ish
  # content (ZIP magic for the zip case, plain text otherwise).
  def attach(import, filename:, content_type:, body:)
    import.archive.attach(io: StringIO.new(body), filename: filename, content_type: content_type)
    import
  end

  it "requires an attached archive" do
    import = user.strava_imports.build
    expect(import).not_to be_valid
    expect(import.errors[:archive]).to be_present
  end

  it "accepts a .zip archive" do
    import = attach(user.strava_imports.build, filename: "export.zip", content_type: "application/zip", body: "PK\x03\x04zip")
    expect(import).to be_valid
  end

  it "rejects a non-zip archive" do
    import = attach(user.strava_imports.build, filename: "run.gpx", content_type: "application/gpx+xml", body: "plain text, not a zip")
    expect(import).not_to be_valid
    expect(import.errors[:archive]).to be_present
  end

  it "defaults to pending" do
    expect(user.strava_imports.build.status).to eq("pending")
  end

  it "assigns a non-sequential public_id on create and uses it for URLs" do
    import = attach(user.strava_imports.build, filename: "export.zip", content_type: "application/zip", body: "PK\x03\x04zip")
    import.save!

    expect(import.public_id).to be_present
    expect(import.public_id).to match(/\A[0-9a-f-]{36}\z/)
    expect(import.to_param).to eq(import.public_id)
  end

  describe "#progress_percent" do
    it "is 0 before any files are counted" do
      expect(user.strava_imports.build.progress_percent).to eq(0)
    end

    it "reflects how many files have been handled" do
      import = user.strava_imports.build(files_total: 8, activities_created: 1, activities_skipped: 1, files_failed: 0)
      expect(import.progress_percent).to eq(25)
    end
  end

  describe ".in_progress" do
    it "matches pending and processing imports only" do
      pending_i = user.strava_imports.create!(status: :pending) { |i| attach(i, filename: "a.zip", content_type: "application/zip", body: "PK\x03\x04") }
      processing_i = user.strava_imports.create!(status: :processing) { |i| attach(i, filename: "b.zip", content_type: "application/zip", body: "PK\x03\x04") }
      user.strava_imports.create!(status: :processed) { |i| attach(i, filename: "c.zip", content_type: "application/zip", body: "PK\x03\x04") }

      expect(user.strava_imports.in_progress).to contain_exactly(pending_i, processing_i)
    end
  end
end
