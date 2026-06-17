Rails.application.config.middleware.insert_before 0, Rack::Cors do
  allow do
    # Fail closed: with CORS_ORIGINS unset, no cross-origin access is permitted.
    origins(*ENV.fetch("CORS_ORIGINS", "").split(",").map(&:strip).reject(&:empty?))

    resource "/api/*",
      headers: :any,
      methods: %i[get post put patch delete options head],
      max_age: 600
  end
end
