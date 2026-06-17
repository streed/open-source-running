class AddShareMaskRadiusToActivities < ActiveRecord::Migration[8.0]
  # Snapshot of the privacy-mask radius (metres) in force when a share link was
  # minted. The public shared view masks against THIS value rather than the
  # owner's current setting, so later shrinking the radius or turning masking off
  # can't retroactively de-mask routes on links already handed out (audit D-3).
  # Null = legacy share or no snapshot; the view falls back to the live setting.
  def change
    add_column :activities, :share_mask_radius_meters, :integer
  end
end
