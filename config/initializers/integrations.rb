# Operator credentials for the optional Garmin / Suunto activity-import
# integrations. Each is independent and DISABLED by default; a self-hoster
# enables one by registering an OAuth app with that provider (both require
# approved developer/partner access) and setting its credentials here.
#
# Static facts (endpoints, scopes) live in app/services/integrations.rb; this
# file holds only the per-instance secrets, env-driven like everything else.
Rails.application.config.x.integrations = ActiveSupport::OrderedOptions.new.tap do |c|
  cast = ActiveModel::Type::Boolean.new

  c.garmin = ActiveSupport::OrderedOptions.new.tap do |g|
    g.enabled = cast.cast(ENV.fetch("GARMIN_ENABLED", "false"))
    g.client_id = ENV["GARMIN_CLIENT_ID"].presence
    g.client_secret = ENV["GARMIN_CLIENT_SECRET"].presence
  end

  c.suunto = ActiveSupport::OrderedOptions.new.tap do |s|
    s.enabled = cast.cast(ENV.fetch("SUUNTO_ENABLED", "false"))
    s.client_id = ENV["SUUNTO_CLIENT_ID"].presence
    s.client_secret = ENV["SUUNTO_CLIENT_SECRET"].presence
    # Azure APIM subscription key, required on every Suunto data request.
    s.subscription_key = ENV["SUUNTO_SUBSCRIPTION_KEY"].presence
  end
end
