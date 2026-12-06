require "test_helper"

class AdminAccessTest < ActiveSupport::TestCase
  setup do
    @original_admin_emails = ENV["ADMIN_EMAILS"]
    ENV["ADMIN_EMAILS"] = "admin@example.org,#{users(:one).email}"
  end

  teardown do
    ENV["ADMIN_EMAILS"] = @original_admin_emails
  end

  test "lets in only users from ADMIN_EMAILS" do
    assert admin?(users(:one))
    assert_not admin?(users(:two))
    assert_not admin?(nil)
  end

  test "lets in any logged in user in development, but not a visitor who is not logged in" do
    Rails.stub(:env, ActiveSupport::EnvironmentInquirer.new("development")) do
      assert admin?(users(:two))
      assert_not admin?(nil)
    end
  end

  private

  def admin?(user)
    rodauth = Struct.new(:rails_account).new(user)
    GoodJobAdmin.matches?(Struct.new(:env).new({ "rodauth" => rodauth }))
  end
end
