require "rails_helper"
require Rails.root.join("db/migrate/20260616220000_add_mask_shared_routes_to_users")

# Drives the real migration up/down to lock in the backfill that carries the old
# radius-0 "off" sentinel into the new boolean. The test DB loads schema.rb (it
# never runs migrations), so this is the only thing exercising that data
# transform. DDL is transactional on Postgres, so the schema changes roll back
# with the example.
RSpec.describe AddMaskSharedRoutesToUsers do
  let(:migration) { described_class.new }

  around { |example| ActiveRecord::Migration.suppress_messages { example.run } }
  after { User.reset_column_information }

  it "carries a legacy 0-radius user to masking-off with a restored radius, and leaves others untouched" do
    legacy = create(:user)
    legacy.update_column(:privacy_zone_radius_meters, 0) # pre-migration "off" sentinel
    kept = create(:user, privacy_zone_radius_meters: 1500) # masking on, custom radius

    migration.down # remove the column → simulate the pre-migration schema
    User.reset_column_information
    migration.up   # re-add the column and run the backfill
    User.reset_column_information

    expect(legacy.reload.mask_shared_routes).to be(false)
    expect(legacy.privacy_zone_radius_meters).to eq(1000)

    expect(kept.reload.mask_shared_routes).to be(true)
    expect(kept.privacy_zone_radius_meters).to eq(1500)
  end

  it "folds the toggle back into the 0-radius sentinel on rollback" do
    off_user = create(:user, mask_shared_routes: false, privacy_zone_radius_meters: 1200)

    migration.down
    User.reset_column_information

    expect(off_user.reload.privacy_zone_radius_meters).to eq(0)
  ensure
    migration.up # restore the column so reset_column_information matches the rolled-back schema
    User.reset_column_information
  end
end
