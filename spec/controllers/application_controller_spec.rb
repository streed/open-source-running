require "rails_helper"

# Guards the systemic fix for audit D-1: authorization must fail loud, not open.
# The full request suite exercises every action under this hook (removing a
# skip_authorization/authorize from any controller fails those specs); this spec
# locks in that the enforcing after_action itself stays wired.
RSpec.describe ApplicationController do
  it "registers an after_action enforcing Pundit authorization" do
    after_filters = described_class._process_action_callbacks
                                   .select { |c| c.kind == :after }
                                   .map(&:filter)
    expect(after_filters).to include(:verify_pundit_checks)
  end
end
