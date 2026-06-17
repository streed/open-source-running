require "active_support/core_ext/integer/time"

Rails.application.configure do
  config.action_mailer.delivery_method = :resend
  config.action_mailer.perform_deliveries = true
  config.action_mailer.raise_delivery_errors = true
  config.action_mailer.default_url_options = { host: ENV.fetch("APP_HOST", "localhost:3000") }
  # Settings specified here will take precedence over those in config/application.rb.

  # Code is not reloaded between requests.
  config.enable_reloading = false

  # Eager load code on boot for better performance and memory savings (ignored by Rake tasks).
  config.eager_load = true

  # Full error reports are disabled.
  config.consider_all_requests_local = false

  # Turn on fragment caching in view templates.
  config.action_controller.perform_caching = true

  # Cache assets for far-future expiry since they are all digest stamped.
  config.public_file_server.headers = { "cache-control" => "public, max-age=#{1.year.to_i}" }

  # Enable serving of images, stylesheets, and JavaScripts from an asset server.
  # config.asset_host = "http://assets.example.com"

  # Storage backend, env-driven (see config/storage.yml). Defaults to local disk
  # for the simplest single-node case, but any multi-process deploy (separate web
  # + Sidekiq worker, e.g. Railway) must set STORAGE_SERVICE=s3 so both processes
  # share uploaded GPX files and photos.
  config.active_storage.service = ENV.fetch("STORAGE_SERVICE", "local").to_sym

  # Secure by default: enforce HTTPS in production so session, CSRF, and
  # remember-me cookies are flagged Secure and HSTS is emitted (audit MEDIUM-6).
  # force_ssl is what marks cookies Secure + sends HSTS — assume_ssl alone does
  # not. Self-hosters intentionally serving plain HTTP set FORCE_SSL=false (and
  # those behind a TLS-terminating proxy that doesn't forward X-Forwarded-Proto
  # set ASSUME_SSL=true).
  config.assume_ssl = ActiveModel::Type::Boolean.new.cast(ENV.fetch("ASSUME_SSL", "false"))
  config.force_ssl = ActiveModel::Type::Boolean.new.cast(ENV.fetch("FORCE_SSL", "true"))

  # Keep the health check reachable over plain HTTP (load balancers / uptime
  # probes) without an HTTPS redirect, even when force_ssl is on.
  config.ssl_options = { redirect: { exclude: ->(request) { request.path == "/up" } } }

  # Log to STDOUT with the current request id as a default log tag.
  config.log_tags = [ :request_id ]
  config.logger   = ActiveSupport::TaggedLogging.logger(STDOUT)

  # Change to "debug" to log everything (including potentially personally-identifiable information!).
  config.log_level = ENV.fetch("RAILS_LOG_LEVEL", "info")

  # Prevent health checks from clogging up the logs.
  config.silence_healthcheck_path = "/up"

  # Don't log any deprecations.
  config.active_support.report_deprecations = false

  # Replace the default in-process memory cache store with a durable alternative.
  # config.cache_store = :mem_cache_store

  # Replace the default in-process and non-durable queuing backend for Active Job.
  # config.active_job.queue_adapter = :resque

  # Ignore bad email addresses and do not raise email delivery errors.
  # Set this to true and configure the email server for immediate delivery to raise delivery errors.
  # config.action_mailer.raise_delivery_errors = false

  # Set host to be used by links generated in mailer templates.
  config.action_mailer.default_url_options = { host: ENV.fetch("APP_HOST", "localhost:3000") }

  # Specify outgoing SMTP server. Remember to add smtp/* credentials via bin/rails credentials:edit.
  # config.action_mailer.smtp_settings = {
  #   user_name: Rails.application.credentials.dig(:smtp, :user_name),
  #   password: Rails.application.credentials.dig(:smtp, :password),
  #   address: "smtp.example.com",
  #   port: 587,
  #   authentication: :plain
  # }

  # Enable locale fallbacks for I18n (makes lookups for any locale fall back to
  # the I18n.default_locale when a translation cannot be found).
  config.i18n.fallbacks = true

  # Do not dump schema after migrations.
  config.active_record.dump_schema_after_migration = false

  # Only use :id for inspections in production.
  config.active_record.attributes_for_inspect = [ :id ]

  # DNS-rebinding / Host-header protection: when APP_HOST is set, only accept
  # requests for that host (and its subdomains). Left open when unset so a bare
  # `docker run` without APP_HOST still works. The health check is exempt so
  # load-balancer probes (which hit the pod IP) keep working (audit hardening).
  if (app_host = ENV["APP_HOST"].presence)
    config.hosts << app_host.split(":").first
    config.host_authorization = { exclude: ->(request) { request.path == "/up" } }
  end
end
