class AddMaskSharedRoutesToUsers < ActiveRecord::Migration[8.1]
  # Splits "whether to hide a shared route's start/end" out of the radius. The
  # radius now only controls *how much* is hidden; this boolean is the on/off
  # switch. On by default, matching the prior 1 km-radius default.
  def up
    add_column :users, :mask_shared_routes, :boolean, null: false, default: true

    # Preserve behavior: a 0 radius used to mean "off". Carry that into the new
    # toggle, then restore a meaningful positive radius so re-enabling does
    # something.
    execute "UPDATE users SET mask_shared_routes = FALSE WHERE privacy_zone_radius_meters = 0"
    execute "UPDATE users SET privacy_zone_radius_meters = 1000 WHERE privacy_zone_radius_meters = 0"
  end

  def down
    # Fold the toggle back into the 0-radius sentinel the old code understood.
    execute "UPDATE users SET privacy_zone_radius_meters = 0 WHERE mask_shared_routes = FALSE"
    remove_column :users, :mask_shared_routes
  end
end
