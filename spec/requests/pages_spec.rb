require "rails_helper"

RSpec.describe "Landing & registration", type: :request do
  before { complete_setup! }

  it "shows the landing page when signed out" do
    get root_path
    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Your runs, your data")
  end

  it "blocks sign up when registration is disabled" do
    allow(AppConfig).to receive(:registration_enabled?).and_return(false)
    get new_user_registration_path
    expect(response).to redirect_to(new_user_session_path)
  end

  it "allows sign up when registration is enabled" do
    allow(AppConfig).to receive(:registration_enabled?).and_return(true)
    get new_user_registration_path
    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Create your account")
  end
end
