require "test_helper"

class RailsConsoleTest < ActiveSupport::TestCase
  test "command in development" do
    Rails.stub(:env, ActiveSupport::EnvironmentInquirer.new("development")) do
      assert_equal "bin/rails console", RailsConsole.command
    end
  end

  test "command in a preview" do
    with_env("PREVIEW_ID" => "p123") do
      assert_equal "bin/preview console p123 portal", RailsConsole.command
    end
  end

  test "no command elsewhere" do
    with_env("PREVIEW_ID" => nil) do
      assert_nil RailsConsole.command
    end
  end
end
