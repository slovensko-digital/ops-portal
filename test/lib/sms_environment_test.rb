require "test_helper"

class SmsEnvironmentTest < ActiveSupport::TestCase
  CONFIGURED = SmsEnvironment::REQUIRED_ENV.index_with { "value" }.freeze

  test "is configured when every required variable is set" do
    with_env(CONFIGURED) do
      assert SmsEnvironment.configured?
    end
  end

  test "is not configured when a required variable is unset" do
    with_env(CONFIGURED.merge("AWS_SECRET_ACCESS_KEY" => nil)) do
      assert_not SmsEnvironment.configured?
    end
  end

  test "is not configured when a required variable is blank" do
    with_env(CONFIGURED.merge("AWS_REGION" => "")) do
      assert_not SmsEnvironment.configured?
    end
  end

  private

  def with_env(vars)
    old = vars.keys.index_with { |key| ENV[key] }
    vars.each { |key, value| ENV[key] = value }
    yield
  ensure
    old.each { |key, value| ENV[key] = value }
  end
end
