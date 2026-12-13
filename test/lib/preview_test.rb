require "test_helper"

class PreviewTest < ActiveSupport::TestCase
  test "enabled when PREVIEW_ID is set" do
    with_env("PREVIEW_ID" => "p123") do
      assert Preview.enabled?
      assert_equal "p123", Preview.id
    end
  end

  test "not enabled without PREVIEW_ID" do
    with_env("PREVIEW_ID" => nil) do
      assert_not Preview.enabled?
    end
  end

  test "not enabled when PREVIEW_ID is blank" do
    with_env("PREVIEW_ID" => "") do
      assert_not Preview.enabled?
    end
  end
end
