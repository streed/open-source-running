require "rails_helper"

RSpec.describe User, "shared-route privacy" do
  it "hides shared-route start/end by default, at a 1 km radius" do
    user = create(:user)
    expect(user.mask_shared_routes).to be(true)
    expect(user.privacy_zone_radius_meters).to eq(1000)
  end

  it "applies the radius only while hiding is enabled" do
    user = build(:user, privacy_zone_radius_meters: 800)
    expect(user.shared_route_mask_radius_meters).to eq(800)

    user.mask_shared_routes = false
    expect(user.shared_route_mask_radius_meters).to eq(0) # 0 makes Privacy::RouteMask a no-op
  end

  it "accepts a radius from 1 m up to 5 km" do
    expect(build(:user, privacy_zone_radius_meters: 1)).to be_valid
    expect(build(:user, privacy_zone_radius_meters: 5000)).to be_valid
  end

  it "rejects a zero, negative, or oversized radius" do
    expect(build(:user, privacy_zone_radius_meters: 0)).not_to be_valid
    expect(build(:user, privacy_zone_radius_meters: -1)).not_to be_valid
    expect(build(:user, privacy_zone_radius_meters: 6000)).not_to be_valid
  end
end
