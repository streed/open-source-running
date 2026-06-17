require "rails_helper"
require Rails.root.join("db/migrate/20260617140000_add_onboarded_at_to_users")

# Drives the real migration up/down to lock in the backfill that grandfathers
# every account existing at migration time (so only NEW sign-ups are gated into
# onboarding). The test DB loads schema.rb and never runs migrations, so this is
# the only thing exercising that data transform. DDL is transactional on
# Postgres, so the schema changes roll back with the example.
RSpec.describe AddOnboardedAtToUsers do
  let(:migration) { described_class.new }

  around { |example| ActiveRecord::Migration.suppress_messages { example.run } }
  after { User.reset_column_information }

  it "grandfathers every account that existed at migration time" do
    existing = create(:user, :needs_onboarding) # onboarded_at nil to start

    migration.down # drop the column → simulate the pre-migration schema
    User.reset_column_information
    migration.up   # re-add the column and run the backfill
    User.reset_column_information

    expect(existing.reload).to be_onboarded
    expect(existing.onboarded_at).to be_present
  end

  it "leaves the column nullable so sign-ups created after the migration are un-onboarded" do
    create(:user) # a pre-existing account, grandfathered by the backfill

    migration.down
    User.reset_column_information
    migration.up
    User.reset_column_information

    # Created after the backfill ran, bypassing the factory's onboarded_at default
    # to exercise the bare column default (nil, not a stamped value).
    fresh = User.create!(
      email: "after-migration@example.com", password: "password",
      time_zone: "UTC", confirmed_at: Time.current
    )

    expect(fresh.onboarded_at).to be_nil
    expect(fresh).not_to be_onboarded
  end
end
