class AddShareTokenToActivities < ActiveRecord::Migration[8.1]
  def change
    # Present => the activity has a public read-only share link. nil => private.
    add_column :activities, :share_token, :string
    add_index :activities, :share_token, unique: true
  end
end
