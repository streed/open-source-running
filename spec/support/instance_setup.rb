# Helpers for the first-run setup wizard. Most specs exercise an
# already-configured instance, so they mark setup complete to bypass the
# require_setup guard. Specs that test the wizard itself leave it pending.
module InstanceSetupHelpers
  def complete_setup!
    Setting.find_or_create_by!(singleton_guard: true) do |setting|
      setting.setup_completed_at = Time.current
    end
  end
end

RSpec.configure do |config|
  config.include InstanceSetupHelpers
end
