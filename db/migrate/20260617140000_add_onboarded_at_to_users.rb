class AddOnboardedAtToUsers < ActiveRecord::Migration[8.0]
  # New sign-ups must complete a short onboarding step (weight + heart rates,
  # which the metrics pipeline needs) before they can use the app. onboarded_at
  # records when they did; nil means "still owes us their details". A throwaway
  # model is used for the backfill so the migration doesn't couple to the real
  # User model (and its Devise/validation callbacks).
  class MigrationUser < ActiveRecord::Base
    self.table_name = "users"
  end

  def up
    add_column :users, :onboarded_at, :datetime

    # Grandfather every existing account: only NEW sign-ups should be gated.
    MigrationUser.reset_column_information
    MigrationUser.update_all(onboarded_at: Time.current)
  end

  def down
    remove_column :users, :onboarded_at
  end
end
