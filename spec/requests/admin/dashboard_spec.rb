require "rails_helper"

RSpec.describe "Admin::Dashboard", type: :request do
  it "renders the overview for an admin" do
    sign_in create(:user, :admin)

    get admin_root_path

    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Capabilities")
    expect(response.body).to include("Background jobs")
  end

  it "redirects a signed-in non-admin away" do
    create(:user, :admin)        # instance has an admin (and setup is complete)
    sign_in create(:user)        # a regular member

    get admin_root_path

    expect(response).to redirect_to(root_path)
  end

  it "sends anonymous visitors to sign in" do
    create(:user, :admin)        # so the request isn't bounced to first-run setup

    get admin_root_path

    expect(response).to redirect_to(new_user_session_path)
  end
end
