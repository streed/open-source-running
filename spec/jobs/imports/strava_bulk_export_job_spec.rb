require "rails_helper"

RSpec.describe Imports::StravaBulkExportJob do
  it "delegates to Imports::StravaBulkExport" do
    import = create(:user).strava_imports.build
    import.archive.attach(io: StringIO.new("PK\x03\x04"), filename: "e.zip", content_type: "application/zip")
    import.save!

    expect(Imports::StravaBulkExport).to receive(:call).with(import)
    described_class.perform_now(import.id)
  end

  it "is a no-op for a missing import" do
    expect(Imports::StravaBulkExport).not_to receive(:call)
    expect { described_class.perform_now(-1) }.not_to raise_error
  end
end
