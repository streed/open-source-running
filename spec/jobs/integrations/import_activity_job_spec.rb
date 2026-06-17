require "rails_helper"

RSpec.describe Integrations::ImportActivityJob do
  it "delegates to Integrations::ImportActivity" do
    connection = create(:provider_connection_values)
    expect(Integrations::ImportActivity).to receive(:call).with(connection, "55", download_ref: "https://cb")
    described_class.perform_now(connection.id, "55", "https://cb")
  end

  it "is a no-op for a missing connection" do
    expect(Integrations::ImportActivity).not_to receive(:call)
    expect { described_class.perform_now(-1, "55") }.not_to raise_error
  end
end
