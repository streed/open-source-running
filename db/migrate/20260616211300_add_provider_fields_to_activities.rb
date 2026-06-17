class AddProviderFieldsToActivities < ActiveRecord::Migration[8.1]
  def change
    add_column :activities, :provider, :string
    add_column :activities, :external_id, :string
    add_column :activities, :synced_from_provider_at, :datetime

    # Dedup imported activities (a provider may re-deliver the same workout).
    # Manual uploads keep provider NULL and are exempt from the constraint.
    add_index :activities, [ :user_id, :provider, :external_id ],
              unique: true, where: "provider IS NOT NULL",
              name: "index_activities_on_user_provider_external_id"
  end
end
