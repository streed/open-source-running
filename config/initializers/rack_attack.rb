class Rack::Attack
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
