class AddPrivacyZoneToUsers < ActiveRecord::Migration[8.1]
  def change
    # Radius (meters) around a route's start and end hidden on shared views.
    # 0 disables it; defaults to 1 km.
    add_column :users, :privacy_zone_radius_meters, :integer, null: false, default: 1000
  end
end
