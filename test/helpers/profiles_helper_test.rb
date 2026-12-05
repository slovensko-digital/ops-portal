require "test_helper"

class ProfilesHelperTest < ActionView::TestCase
  setup do
    @user = users(:non_full_access)
  end

  test "verification code command reads the code with rails runner in development" do
    Rails.stub(:env, ActiveSupport::EnvironmentInquirer.new("development")) do
      assert_equal "bin/rails runner 'puts User.find(#{@user.id}).phone_verification_code'",
        verification_code_command(@user)
    end
  end

  test "verification code command reads the code in the preview's console" do
    with_env("PREVIEW_ID" => "p123") do
      assert_equal "bin/preview console p123 portal\nUser.find(#{@user.id}).phone_verification_code",
        verification_code_command(@user)
    end
  end

  test "verification code command is not shown elsewhere" do
    with_env("PREVIEW_ID" => nil) do
      assert_nil verification_code_command(@user)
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
