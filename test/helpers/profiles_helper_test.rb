require "test_helper"

class ProfilesHelperTest < ActionView::TestCase
  test "rails console command in development" do
    Rails.stub(:env, ActiveSupport::EnvironmentInquirer.new("development")) do
      assert_equal [ "bin/rails console" ], yielded_commands
    end
  end

  test "rails console command in a preview" do
    with_env("PREVIEW_ID" => "p123") do
      assert_equal [ "bin/preview console p123 portal" ], yielded_commands
    end
  end

  test "no rails console command elsewhere" do
    with_env("PREVIEW_ID" => nil) do
      assert_empty yielded_commands
    end
  end

  private

  def yielded_commands
    commands = []
    rails_console_command { |command| commands << command }
    commands
  end

  def with_env(vars)
    old = vars.keys.index_with { |key| ENV[key] }
    vars.each { |key, value| ENV[key] = value }
    yield
  ensure
    old.each { |key, value| ENV[key] = value }
  end
end
