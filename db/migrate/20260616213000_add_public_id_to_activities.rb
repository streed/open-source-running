class AddPublicIdToActivities < ActiveRecord::Migration[8.1]
  # Non-sequential public identifier so activity URLs (/activities/:id, and the
  # nested share/reprocess routes) don't leak a guessable, enumerable integer.
  # Generated in Ruby on create (mirroring Activity#share_token and
  # StravaImport#public_id), so no pgcrypto extension is required and the value
  # is present in-memory right after save.
  def up
    add_column :activities, :public_id, :uuid

    Activity.reset_column_information
    Activity.where(public_id: nil).find_each do |activity|
      activity.update_columns(public_id: SecureRandom.uuid)
    end

    change_column_null :activities, :public_id, false
    add_index :activities, :public_id, unique: true
  end

  def down
    remove_column :activities, :public_id
  end
end
