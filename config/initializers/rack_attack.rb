class Rack::Attack
  # Use a shared Redis store for throttle counters when REDIS_URL is set, so
  # limits hold across multiple web processes/nodes rather than per-process
  # (audit hardening). Falls back to the Rails cache otherwise; never wired in
  # test, which has no Redis and counts on the default in-memory store.
  if ENV["REDIS_URL"].present? && !Rails.env.test?
    Rack::Attack.cache.store = ActiveSupport::Cache::RedisCacheStore.new(url: ENV["REDIS_URL"])
  end

  # Health checks and probes shouldn't ever be throttled.
  safelist("health") { |req| req.path == "/up" }

  throttle("req/ip", limit: 300, period: 5.minutes) { |req| req.ip }

  throttle("logins/ip", limit: 5, period: 20.seconds) do |req|
    req.ip if req.path == "/users/sign_in" && req.post?
  end

  throttle("logins/email", limit: 5, period: 20.seconds) do |req|
    if req.path == "/users/sign_in" && req.post?
      req.params.dig("user", "email")&.downcase&.strip
    end
  end

  throttle("signups/ip", limit: 5, period: 1.hour) do |req|
    req.ip if req.path == "/users" && req.post?
  end

  throttle("password_resets/ip", limit: 5, period: 1.hour) do |req|
    req.ip if req.path == "/users/password" && req.post?
  end

  # Confirmation- and unlock-instruction resends both email an attacker-supplied
  # address, so bound them like password resets to blunt mail-flooding and
  # enumeration (audit LOW-3).
  throttle("confirmations/ip", limit: 5, period: 1.hour) do |req|
    req.ip if req.path == "/users/confirmation" && req.post?
  end

  throttle("unlocks/ip", limit: 5, period: 1.hour) do |req|
    req.ip if req.path == "/users/unlock" && req.post?
  end

  # Reprocessing re-downloads the GPX, recomputes metrics, and re-hits the
  # metered shade API, so give it a dedicated low ceiling (audit MEDIUM-5).
  throttle("reprocess/ip", limit: 10, period: 1.minute) do |req|
    req.ip if req.path.match?(%r{\A/activities/[^/]+/reprocess\z}) && req.post?
  end

  # Provider webhooks are server-to-server and can legitimately burst when a user
  # syncs many activities at once, so give them a higher ceiling than the global
  # per-IP rule — but still bounded to blunt abuse of these public endpoints.
  throttle("webhooks/ip", limit: 120, period: 1.minute) do |req|
    req.ip if req.path.start_with?("/webhooks/") && req.post?
  end
end

ActiveSupport::Notifications.subscribe("throttle.rack_attack") do |_, _, _, _, payload|
  Rails.logger.warn "[Rack::Attack] Throttled #{payload[:request].ip}"
end
