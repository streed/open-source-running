module Admin
  # Configure Garmin / Suunto OAuth credentials from the dashboard. Stored
  # encrypted and resolved per-request by the OmniAuth setup phase; ENV still wins
  # and renders a provider read-only (AppConfig#integration_env_pinned?).
  class IntegrationsController < BaseController
    # Gated by require_admin; edits the singleton Setting, not a user record (audit D-1).
    before_action :skip_authorization

    def edit
      @setting = settings_row
      @providers = Integrations::PROVIDERS.values
    end

    def update
      @setting = settings_row
      @providers = Integrations::PROVIDERS.values

      results = @providers.map do |provider|
        Settings::ApplyIntegrations.call(setting: @setting, provider: provider.key, attributes: provider_params(provider.key))
      end

      if results.all?(&:success?)
        audit!("integrations.update", providers: @providers.map(&:key).join(","))
        redirect_to edit_admin_integrations_path, notice: "Integrations saved."
      else
        flash.now[:alert] = "Could not save integrations."
        render :edit, status: :unprocessable_content
      end
    end

    private

    def settings_row
      Setting.instance || Setting.new(singleton_guard: true)
    end

    def provider_params(key)
      params.fetch(key, {}).permit(:enabled, :client_id, :client_secret, :subscription_key, :webhook_token)
    end
  end
end
