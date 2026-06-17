# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_06_17_170056) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "active_storage_attachments", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.bigint "record_id", null: false
    t.string "record_type", null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", force: :cascade do |t|
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.string "content_type"
    t.datetime "created_at", null: false
    t.string "filename", null: false
    t.string "key", null: false
    t.text "metadata"
    t.string "service_name", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "activities", force: :cascade do |t|
    t.string "activity_type", default: "run", null: false
    t.integer "average_cadence"
    t.float "average_grade"
    t.integer "average_heart_rate"
    t.float "average_speed_mps"
    t.jsonb "bounds", default: {}, null: false
    t.string "calorie_model"
    t.integer "calories"
    t.datetime "created_at", null: false
    t.text "description"
    t.float "distance_meters"
    t.integer "elapsed_time_seconds"
    t.float "elevation_gain_meters"
    t.float "elevation_loss_meters"
    t.string "external_id"
    t.float "gap_seconds_per_km"
    t.jsonb "hr_zone_seconds", default: [], null: false
    t.float "max_elevation_meters"
    t.integer "max_heart_rate"
    t.float "max_speed_mps"
    t.float "min_elevation_meters"
    t.integer "moving_time_seconds"
    t.text "processing_error"
    t.string "provider"
    t.uuid "public_id", null: false
    t.integer "relative_effort"
    t.integer "share_mask_radius_meters"
    t.string "share_token"
    t.string "source_filename"
    t.jsonb "splits", default: [], null: false
    t.datetime "started_at"
    t.integer "status", default: 0, null: false
    t.datetime "synced_from_provider_at"
    t.string "time_zone"
    t.string "title"
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.float "vam_meters_per_hour"
    t.index ["public_id"], name: "index_activities_on_public_id", unique: true
    t.index ["share_token"], name: "index_activities_on_share_token", unique: true
    t.index ["status"], name: "index_activities_on_status"
    t.index ["user_id", "provider", "external_id"], name: "index_activities_on_user_provider_external_id", unique: true, where: "(provider IS NOT NULL)"
    t.index ["user_id", "started_at"], name: "index_activities_on_user_id_and_started_at"
    t.index ["user_id"], name: "index_activities_on_user_id"
  end

  create_table "activity_streams", force: :cascade do |t|
    t.bigint "activity_id", null: false
    t.datetime "created_at", null: false
    t.jsonb "data", default: {}, null: false
    t.integer "point_count", default: 0, null: false
    t.datetime "updated_at", null: false
    t.index ["activity_id"], name: "index_activity_streams_on_activity_id", unique: true
  end

  create_table "best_efforts", force: :cascade do |t|
    t.bigint "activity_id", null: false
    t.datetime "created_at", null: false
    t.integer "distance_meters", null: false
    t.string "distance_name", null: false
    t.integer "elapsed_time_seconds", null: false
    t.datetime "started_at"
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["activity_id", "distance_meters"], name: "index_best_efforts_on_activity_id_and_distance_meters"
    t.index ["activity_id"], name: "index_best_efforts_on_activity_id"
    t.index ["user_id", "distance_meters", "elapsed_time_seconds"], name: "idx_on_user_id_distance_meters_elapsed_time_seconds_e3c6d8f7dd"
    t.index ["user_id"], name: "index_best_efforts_on_user_id"
  end

  create_table "provider_connections", force: :cascade do |t|
    t.text "access_token"
    t.datetime "created_at", null: false
    t.text "error_message"
    t.string "external_user_id"
    t.datetime "last_synced_at"
    t.string "provider", null: false
    t.text "refresh_token"
    t.string "scopes"
    t.integer "status", default: 0, null: false
    t.datetime "token_expires_at"
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["provider", "external_user_id"], name: "index_connections_unique_connected_external_account", unique: true, where: "(status = 0)"
    t.index ["provider", "external_user_id"], name: "index_provider_connections_on_provider_and_external_user_id"
    t.index ["user_id", "provider"], name: "index_provider_connections_on_user_id_and_provider", unique: true
    t.index ["user_id"], name: "index_provider_connections_on_user_id"
  end

  create_table "settings", force: :cascade do |t|
    t.string "app_name"
    t.string "app_tagline"
    t.datetime "created_at", null: false
    t.string "email_backend"
    t.string "garmin_client_id"
    t.text "garmin_client_secret"
    t.boolean "garmin_enabled"
    t.text "garmin_webhook_token"
    t.string "mail_from"
    t.boolean "multi_user"
    t.boolean "registration_enabled"
    t.boolean "require_email_confirmation"
    t.text "resend_api_key"
    t.datetime "setup_completed_at"
    t.text "shade_api_key"
    t.boolean "shade_enabled"
    t.boolean "singleton_guard", default: true, null: false
    t.string "smtp_address"
    t.string "smtp_authentication"
    t.string "smtp_domain"
    t.boolean "smtp_enable_starttls"
    t.text "smtp_password"
    t.integer "smtp_port"
    t.string "smtp_user_name"
    t.string "suunto_client_id"
    t.text "suunto_client_secret"
    t.boolean "suunto_enabled"
    t.text "suunto_subscription_key"
    t.text "suunto_webhook_token"
    t.datetime "updated_at", null: false
    t.index ["singleton_guard"], name: "index_settings_on_singleton_guard", unique: true
  end

  create_table "shade_analyses", force: :cascade do |t|
    t.bigint "activity_id", null: false
    t.string "canopy_source"
    t.jsonb "counts", default: {}, null: false
    t.datetime "created_at", null: false
    t.string "dem_source"
    t.float "distance_meters"
    t.jsonb "elevation_profile"
    t.text "error_message"
    t.integer "point_count"
    t.datetime "recorded_end"
    t.datetime "recorded_start"
    t.jsonb "route_geojson"
    t.string "schema_version"
    t.float "shade_percent"
    t.float "shade_seconds"
    t.integer "status", default: 0, null: false
    t.float "sun_percent"
    t.float "sun_seconds"
    t.datetime "updated_at", null: false
    t.jsonb "warnings", default: [], null: false
    t.index ["activity_id"], name: "index_shade_analyses_on_activity_id", unique: true
  end

  create_table "strava_imports", force: :cascade do |t|
    t.integer "activities_created", default: 0, null: false
    t.integer "activities_skipped", default: 0, null: false
    t.datetime "created_at", null: false
    t.text "error_message"
    t.jsonb "failures", default: [], null: false
    t.integer "files_failed", default: 0, null: false
    t.integer "files_total", default: 0, null: false
    t.uuid "public_id", null: false
    t.integer "status", default: 0, null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["public_id"], name: "index_strava_imports_on_public_id", unique: true
    t.index ["user_id"], name: "index_strava_imports_on_user_id"
  end

  create_table "users", force: :cascade do |t|
    t.boolean "admin", default: false, null: false
    t.datetime "confirmation_sent_at"
    t.string "confirmation_token"
    t.datetime "confirmed_at"
    t.datetime "created_at", null: false
    t.datetime "current_sign_in_at"
    t.string "current_sign_in_ip"
    t.string "email", default: "", null: false
    t.string "encrypted_password", default: "", null: false
    t.integer "failed_attempts", default: 0, null: false
    t.datetime "last_sign_in_at"
    t.string "last_sign_in_ip"
    t.datetime "locked_at"
    t.boolean "mask_shared_routes", default: true, null: false
    t.integer "max_heart_rate"
    t.string "name"
    t.datetime "onboarded_at"
    t.integer "privacy_zone_radius_meters", default: 1000, null: false
    t.datetime "remember_created_at"
    t.datetime "reset_password_sent_at"
    t.string "reset_password_token"
    t.integer "resting_heart_rate"
    t.integer "sign_in_count", default: 0, null: false
    t.integer "threshold_pace_seconds"
    t.string "time_zone", default: "UTC", null: false
    t.string "unconfirmed_email"
    t.string "unit_preference", default: "metric", null: false
    t.string "unlock_token"
    t.datetime "updated_at", null: false
    t.decimal "weight_kg", precision: 5, scale: 2
    t.index ["confirmation_token"], name: "index_users_on_confirmation_token", unique: true
    t.index ["email"], name: "index_users_on_email", unique: true
    t.index ["reset_password_token"], name: "index_users_on_reset_password_token", unique: true
    t.index ["unlock_token"], name: "index_users_on_unlock_token", unique: true
  end

  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "activities", "users"
  add_foreign_key "activity_streams", "activities"
  add_foreign_key "best_efforts", "activities"
  add_foreign_key "best_efforts", "users"
  add_foreign_key "provider_connections", "users"
  add_foreign_key "shade_analyses", "activities"
  add_foreign_key "strava_imports", "users"
end
