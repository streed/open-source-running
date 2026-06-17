require "rails_helper"

RSpec.describe "Health", type: :request do
  before { create(:user) } # so the first-run wizard doesn't intercept

  it "reports ok when dependencies are healthy" do
    get "/up"
    expect(response).to have_http_status(:ok)
    expect(response.parsed_body["status"]).to eq("ok")
  end

  # audit LOW-1: a dependency outage must not leak DB/Redis host, port, db name,
  # or username to an unauthenticated caller.
  it "never leaks the underlying exception detail on failure" do
    allow(REDIS_POOL).to receive(:with).and_raise(RuntimeError, "connection refused to internal-redis-host:6390")

    get "/up"

    expect(response).to have_http_status(:service_unavailable)
    expect(response.parsed_body).to eq("status" => "error")
    expect(response.body).not_to include("internal-redis-host")
  end
end
