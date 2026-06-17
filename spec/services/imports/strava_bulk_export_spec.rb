require "rails_helper"
require "zip"
require "zlib"

RSpec.describe Imports::StravaBulkExport do
  let(:user) { create(:user) }
  let(:gpx) { File.read(Rails.root.join("spec/fixtures/files/sample_run.gpx")) }

  def build_zip(entries)
    buffer = Zip::OutputStream.write_buffer do |zos|
      entries.each do |name, content|
        zos.put_next_entry(name)
        zos.write(content)
      end
    end
    buffer.rewind
    buffer.read
  end

  def import_for(zip_bytes)
    import = user.strava_imports.build
    import.archive.attach(io: StringIO.new(zip_bytes), filename: "export.zip", content_type: "application/zip")
    import.save!
    import
  end

  let(:csv) do
    <<~CSV
      Activity ID,Activity Date,Activity Name,Activity Type,Activity Description,Filename
      111,2024-06-01,Morning Run,Run,,activities/111.gpx
      222,2024-06-02,Evening Ride,Ride,,activities/222.gpx.gz
    CSV
  end

  it "imports each activity file, handling gzip, dedupe, and bad files" do
    zip = build_zip(
      "activities.csv" => csv,
      "activities/111.gpx" => gpx,
      "activities/222.gpx.gz" => Zlib.gzip(gpx),
      "activities/333.gpx" => "<gpx></gpx>",       # parses to no track points → skipped
      "activities/444.json" => "{}"                # unsupported format → failed
    )
    import = import_for(zip)

    expect { described_class.call(import) }.to have_enqueued_job(ParseActivityJob).twice

    import.reload
    expect(import).to be_processed
    expect(import.activities_created).to eq(2)
    expect(import.activities_skipped).to eq(1) # the GPS-less file is skipped, not failed
    expect(import.files_failed).to eq(1)
    expect(import.files_total).to eq(4)
    expect(user.activities.where(provider: "strava").pluck(:external_id)).to contain_exactly("111", "222")
    expect(user.activities.find_by(external_id: "111").activity_type).to eq("run")    # from CSV "Run"
    expect(user.activities.find_by(external_id: "222").activity_type).to eq("ride")   # from CSV "Ride"
  end

  it "publishes the file total and processing status before importing files" do
    zip = build_zip(
      "activities/111.gpx" => gpx,
      "activities/222.gpx" => gpx
    )
    import = import_for(zip)

    seen = []
    allow(Activities::CreateFromImport).to receive(:call).and_wrap_original do |orig, **kwargs|
      reloaded = StravaImport.find(import.id)
      seen << { status: reloaded.status, files_total: reloaded.files_total }
      orig.call(**kwargs)
    end

    described_class.call(import)

    # By the time the first file is imported, the total is already on the row so
    # the polling page can render "n of N" + a progress bar.
    expect(seen.first).to eq(status: "processing", files_total: 2)
  end

  it "skips activities that were already imported" do
    zip = build_zip("activities/111.gpx" => gpx)
    described_class.call(import_for(zip))

    second = import_for(zip)
    described_class.call(second)
    expect(second.reload.activities_skipped).to eq(1)
    expect(second.activities_created).to eq(0)
  end

  it "counts a GPS-less (empty/indoor) file as skipped rather than failed" do
    import = import_for(build_zip("activities/treadmill.gpx" => "<gpx></gpx>"))

    described_class.call(import)

    import.reload
    expect(import).to be_processed
    expect(import.activities_skipped).to eq(1)
    expect(import.files_failed).to eq(0)
    expect(import.failures).to be_empty
  end

  it "marks the import failed (not stuck processing) and re-raises on an unexpected error" do
    import = import_for(build_zip("activities/111.gpx" => gpx))
    allow(Zip::File).to receive(:open).and_raise("storage exploded")

    expect { described_class.call(import) }.to raise_error("storage exploded")
    expect(import.reload).to be_failed
    expect(import.error_message).to include("storage exploded")
  end

  it "records a corrupt archive as a permanent failure without raising" do
    import = import_for("not a real zip at all")
    allow(Zip::File).to receive(:open).and_raise(Zip::Error, "not a zip")

    result = described_class.call(import)
    expect(result.failure).to eq([ :bad_archive, "not a zip" ])
    expect(import.reload).to be_failed
  end

  # audit HIGH-2: a gzip bomb must be aborted mid-inflate and recorded as a
  # per-file failure, never fully materialized in the worker.
  it "aborts a gzip-bomb entry instead of inflating it" do
    stub_const("#{described_class}::MAX_ENTRY_BYTES", 16 * 1024)
    zip = build_zip(
      "activities/111.gpx" => gpx,                          # 2972 bytes, well under the cap
      "activities/bomb.gpx.gz" => Zlib.gzip("A" * 65_536)   # inflates past the cap
    )
    import = import_for(zip)

    described_class.call(import)
    import.reload

    expect(import).to be_processed
    expect(import.activities_created).to eq(1)              # the good file still imported
    expect(import.files_failed).to eq(1)                    # the bomb was rejected, not inflated
    expect(import.failures.map { |f| f["file"] }).to include("activities/bomb.gpx.gz")
  end

  # audit HIGH-2: an entry-count bomb is a permanent failure, not a retried job.
  it "rejects an archive with too many activity files" do
    stub_const("#{described_class}::MAX_ENTRIES", 1)
    import = import_for(build_zip("activities/111.gpx" => gpx, "activities/222.gpx" => gpx))

    result = described_class.call(import)
    expect(result.failure.first).to eq(:bad_archive)
    expect(import.reload).to be_failed
  end
end
