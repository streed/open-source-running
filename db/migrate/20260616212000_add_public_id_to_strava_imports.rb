class AddPublicIdToStravaImports < ActiveRecord::Migration[8.1]
  # Non-sequential public identifier so import URLs (/strava_imports/:id) don't
  # leak a guessable, enumerable integer. Generated in Ruby on create (mirroring
  # Activity#share_token) rather than via a DB default, so no pgcrypto extension
  # is required and the value is present in-memory right after save.
  def up
    add_column :strava_imports, :public_id, :uuid

    StravaImport.reset_column_information
    StravaImport.where(public_id: nil).find_each do |import|
      import.update_columns(public_id: SecureRandom.uuid)
    end

    change_column_null :strava_imports, :public_id, false
    add_index :strava_imports, :public_id, unique: true
  end

  def down
    remove_column :strava_imports, :public_id
  end
end
