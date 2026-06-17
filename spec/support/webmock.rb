require "webmock/rspec"

# No real HTTP in the test suite. Localhost is allowed for Capybara/driver use.
WebMock.disable_net_connect!(allow_localhost: true)
