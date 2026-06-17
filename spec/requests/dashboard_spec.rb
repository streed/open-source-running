require "rails_helper"

RSpec.describe "Dashboard", type: :request do
  let(:user) { create(:user) }

  before { sign_in user }

  it "renders the dashboard with recent activities" do
    create(:activity, :processed, user: user, title: "Dashboard Run")
    get dashboard_path
    expect(response).to have_http_status(:ok)
    expect(response.body).to include("This week")
    expect(response.body).to include("Dashboard Run")
  end

  it "is the authenticated root path" do
    get root_path
    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Welcome back")
  end
end
