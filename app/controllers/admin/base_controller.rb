module Admin
  # Base for every admin-area controller: authenticated (inherited) and gated to
  # admins. A non-admin hitting any /admin route raises Pundit::NotAuthorizedError,
  # which ApplicationController turns into the standard "not allowed" redirect.
  class BaseController < ApplicationController
    before_action :require_admin

    private

    def require_admin
      raise Pundit::NotAuthorizedError unless current_user&.admin?
    end

    # Append-only audit trail for sensitive admin writes (mail backend, OAuth
    # creds, role/account changes). Gives operators a detection signal on the
    # blast-radius scenarios in audit LOW-4 — e.g. an admin repointing SMTP to
    # capture password-reset tokens. Logged, never rendered.
    def audit!(action, **details)
      detail = details.map { |k, v| "#{k}=#{v.inspect}" }.join(" ")
      Rails.logger.info(
        "[admin-audit] actor=#{current_user&.id}<#{current_user&.email}> action=#{action} #{detail}".strip
      )
    end
  end
end
