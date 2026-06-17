# Configuration for the shady.run shade-analysis integration.
#
# The integration is OPTIONAL. Self-hosters who do not set SHADE_ENABLED=true
# (and a SHADE_API_KEY) simply will not get shade analysis — everything else
# works. Get an API key at https://shady.run.
Rails.application.config.x.shade = ActiveSupport::OrderedOptions.new.tap do |c|
  c.enabled = ActiveModel::Type::Boolean.new.cast(ENV.fetch("SHADE_ENABLED", "false"))
  c.api_url = ENV.fetch("SHADE_API_URL", "https://shady.run")
  c.api_key = ENV["SHADE_API_KEY"].presence
  c.timeout = Integer(ENV.fetch("SHADE_TIMEOUT_SECONDS", "45"))
end
