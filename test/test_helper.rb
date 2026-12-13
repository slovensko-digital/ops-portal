ENV["RAILS_ENV"] ||= "test"

require_relative "support/simplecov_profile"
SimpleCov.command_name "test"
SimpleCov.merge_timeout 3600
SimpleCov.start "ops"

require_relative "../config/environment"
require "rails/test_help"
require "minitest/autorun"
require "webmock/minitest"
require_relative "support/municipality_boundary_test_helper"
require_relative "support/test_timings"
require_relative "test_helpers/env_helper"

Minitest.load_plugins
WebMock.disable_net_connect!(allow_localhost: true)

module ActiveSupport
  class TestCase
    include MunicipalityBoundaryTestHelper
    include EnvHelper

    # PostGIS does not handle process forking well and can cause segfaults
    # in the pg gem when running tests in parallel. Disable parallelization
    # to ensure stable test runs.
    # parallelize(workers: :number_of_processors)

    # Setup all fixtures in test/fixtures/*.yml for all tests in alphabetical order.
    fixtures :all

    # Add more helper methods to be used all tests here...

    # Use the test adapter for Active Job
    ActiveJob::Base.queue_adapter = :test
  end
end
