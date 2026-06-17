RSpec.configure do |config|
  # Lets specs use travel_to/freeze_time when asserting time-zone- or
  # "now"-dependent behaviour (e.g. the dashboard's rolling weekly buckets).
  config.include ActiveSupport::Testing::TimeHelpers
end
