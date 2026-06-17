module Shade
  module_function

  def config
    Rails.application.config.x.shade
  end

  # Shade analysis runs only when the operator has turned it on AND provided an
  # API key. Otherwise the app degrades gracefully (analyses are "skipped").
  def enabled?
    config.enabled && config.api_key.present?
  end

  def client
    Client.new(api_key: config.api_key, base_url: config.api_url, timeout: config.timeout)
  end
end
