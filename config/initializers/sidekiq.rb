Sidekiq.configure_server do |config|
  config.redis = { url: ENV.fetch("REDIS_URL", "redis://localhost:6379/0") }
  config.concurrency = Integer(ENV.fetch("SIDEKIQ_CONCURRENCY", 5))
  # Recurring jobs are auto-loaded from config/schedule.yml by sidekiq-cron on
  # startup (the file must be a YAML mapping — it ships as an empty `{}`).
end

Sidekiq.configure_client do |config|
  config.redis = { url: ENV.fetch("REDIS_URL", "redis://localhost:6379/0") }
end
