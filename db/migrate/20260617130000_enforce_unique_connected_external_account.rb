class EnforceUniqueConnectedExternalAccount < ActiveRecord::Migration[8.0]
  # Prevent the same external provider account (provider + external_user_id) from
  # being linked as `connected` to more than one user. Without this, an
  # unauthenticated provider webhook keyed on external_user_id could route a
  # victim's import into a different user's account (audit D-2 / MEDIUM-1). The
  # index is partial on status=0 (connected) so a stale `error`/`revoked` row from
  # a previous owner never blocks a fresh connection.
  def up
    add_index :provider_connections, [ :provider, :external_user_id ],
              unique: true,
              where: "status = 0",
              name: "index_connections_unique_connected_external_account"
  end

  def down
    remove_index :provider_connections,
                 name: "index_connections_unique_connected_external_account"
  end
end
