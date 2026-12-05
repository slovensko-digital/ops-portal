require "test_helper"

class PreviewEnvironmentTest < ActiveSupport::TestCase
  test "preview when PREVIEW_ID is set" do
    with_env("PREVIEW_ID" => "p123") do
      assert Rails.env.preview?
    end
  end

  test "not a preview without PREVIEW_ID" do
    with_env("PREVIEW_ID" => nil) do
      assert_not Rails.env.preview?
    end
  end
end
