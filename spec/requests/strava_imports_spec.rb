require "rails_helper"

RSpec.describe "StravaImports", type: :request do
  let(:user) { create(:user) }

  before { sign_in user }

  def zip_upload
    file = Tempfile.new([ "export", ".zip" ])
    file.binmode
    file.write("PK\x03\x04 minimal zip")
    file.rewind
    Rack::Test::UploadedFile.new(file.path, "application/zip", original_filename: "export.zip")
  end

  it "renders the upload form" do
    get new_strava_import_path
    expect(response).to have_http_status(:ok)
  end

  it "creates an import and enqueues processing" do
    expect do
      post strava_imports_path, params: { strava_import: { archive: zip_upload } }
    end.to change(user.strava_imports, :count).by(1).and have_enqueued_job(Imports::StravaBulkExportJob)

    expect(response).to redirect_to(strava_import_path(StravaImport.last))
  end

  it "shows an import's progress in a self-refreshing turbo frame (no meta refresh)" do
    import = user.strava_imports.build(status: :processing, files_total: 4, activities_created: 1)
    import.archive.attach(io: StringIO.new("PK\x03\x04"), filename: "e.zip", content_type: "application/zip")
    import.save!

    get strava_import_path(import)
    expect(response).to have_http_status(:ok)
    expect(response.body).to include(%(id="status_strava_import_#{import.id}"))
    expect(response.body).to include("data-controller=\"import-progress\"")
    expect(response.body).not_to include("http-equiv=\"refresh\"")
  end

  it "stops refreshing once the import has finished" do
    import = user.strava_imports.build(status: :processed, files_total: 4, activities_created: 4)
    import.archive.attach(io: StringIO.new("PK\x03\x04"), filename: "e.zip", content_type: "application/zip")
    import.save!

    get strava_import_path(import)
    expect(response.body).not_to include("data-controller=\"import-progress\"")
  end

  it "addresses imports by their non-sequential public_id, not the integer PK" do
    import = user.strava_imports.build
    import.archive.attach(io: StringIO.new("PK\x03\x04"), filename: "e.zip", content_type: "application/zip")
    import.save!

    expect(import.to_param).to eq(import.public_id)
    expect(import.to_param).not_to eq(import.id.to_s)

    get strava_import_path(import)
    expect(response).to have_http_status(:ok)
    expect(request.path).to include(import.public_id)
  end

  it "redirects to an already-running import instead of starting another" do
    running = user.strava_imports.create!(status: :processing) do |i|
      i.archive.attach(io: StringIO.new("PK\x03\x04"), filename: "e.zip", content_type: "application/zip")
    end

    get new_strava_import_path
    expect(response).to redirect_to(strava_import_path(running))

    expect do
      post strava_imports_path, params: { strava_import: { archive: zip_upload } }
    end.not_to change(user.strava_imports, :count)
    expect(response).to redirect_to(strava_import_path(running))
  end
end
