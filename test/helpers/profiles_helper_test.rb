require "test_helper"

class ProfilesHelperTest < ActionView::TestCase
  test "rails console command in development" do
    Rails.stub(:env, ActiveSupport::EnvironmentInquirer.new("development")) do
      assert_equal "bin/rails console", rails_console_command
    end
  end

  test "rails console command in a preview" do
    with_env("PREVIEW_ID" => "p123") do
      assert_equal "bin/preview console p123 portal", rails_console_command
    end
  end

  test "no rails console command elsewhere" do
    with_env("PREVIEW_ID" => nil) do
      assert_nil rails_console_command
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
