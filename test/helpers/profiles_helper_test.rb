require "test_helper"

class ProfilesHelperTest < ActionView::TestCase
  test "rails console command in a preview" do
    with_env("PREVIEW_ID" => "p123") do
      assert_equal "bin/preview console p123 portal", rails_console_command
    end
  end

  test "rails console command locally" do
    with_env("PREVIEW_ID" => nil) do
      assert_equal "bin/rails console", rails_console_command
    end
  end
end
