require "rails_helper"

RSpec.describe "Profiles", type: :request do
  let(:user) { create(:user) }

  before { sign_in user }

  it "renders the settings form" do
    get edit_profile_path
    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Settings")
  end

  it "updates units and weight" do
    patch profile_path, params: { user: { unit_preference: "imperial", weight_kg: 72.5 } }

    expect(response).to redirect_to(edit_profile_path)
    user.reload
    expect(user.unit_preference).to eq("imperial")
    expect(user.weight_kg).to eq(72.5)
  end

  it "rejects invalid input" do
    patch profile_path, params: { user: { max_heart_rate: -5 } }
    expect(response).to have_http_status(:unprocessable_entity)
  end

  it "turns off start/end hiding for shared routes" do
    expect(user.mask_shared_routes).to be(true)

    patch profile_path, params: { user: { mask_shared_routes: "0", privacy_zone_radius_meters: 1500 } }

    expect(response).to redirect_to(edit_profile_path)
    user.reload
    expect(user.mask_shared_routes).to be(false)
    expect(user.privacy_zone_radius_meters).to eq(1500)
  end
end
