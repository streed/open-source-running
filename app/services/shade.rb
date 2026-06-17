module Shade
  module_function

  # Shade analysis runs only when the operator has turned it on AND provided an
  # API key. Otherwise the app degrades gracefully (analyses are "skipped").
  # Resolved through AppConfig (ENV → admin dashboard → default) per call, so a
  # dashboard change takes effect without a restart.
  def enabled?
    AppConfig.shade_enabled?
  end

  def client
    Client.new(api_key: AppConfig.shade_api_key, base_url: AppConfig.shade_api_url, timeout: AppConfig.shade_timeout)
  end
end
