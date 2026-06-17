require "rails_helper"

RSpec.describe Integrations::ImportActivity do
  let(:user) { create(:user) }
  let(:connection) do
    user.provider_connections.create!(provider: "suunto", external_user_id: "s1",
                                      access_token: "at", refresh_token: "rt")
  end
  let(:gpx) { File.read(Rails.root.join("spec/fixtures/files/sample_run.gpx")) }
  let(:adapter) { instance_double(Integrations::Suunto) }

  it "downloads, imports, and marks the connection synced" do
    allow(adapter).to receive(:fetch_activity).and_return(Integrations::Download.new(format: :gpx, data: gpx))

    expect do
      result = described_class.call(connection, "999", adapter: adapter)
      expect(result).to be_success
      expect(result.value!.external_id).to eq("999")
    end.to change(user.activities, :count).by(1).and have_enqueued_job(ParseActivityJob)

    expect(connection.reload.last_synced_at).to be_present
  end

  it "treats an already-imported activity as a duplicate success" do
    allow(adapter).to receive(:fetch_activity).and_return(Integrations::Download.new(format: :gpx, data: gpx))
    described_class.call(connection, "999", adapter: adapter)

    result = described_class.call(connection, "999", adapter: adapter)
    expect(result.value!).to eq(:duplicate)
  end

  it "refuses to import for a revoked connection" do
    connection.update!(status: :revoked)
    expect(described_class.call(connection, "1", adapter: adapter).failure).to eq(:not_connected)
  end

  it "marks the connection errored when the download fails" do
    allow(adapter).to receive(:fetch_activity).and_raise(Integrations::Adapter::Error, "boom")

    result = described_class.call(connection, "1", adapter: adapter)
    expect(result.failure).to eq([ :download_failed, "boom" ])
    expect(connection.reload).to be_error
  end
end
