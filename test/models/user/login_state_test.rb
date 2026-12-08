require "test_helper"

class User::LoginStateTest < ActiveSupport::TestCase
  setup do
    @user = users(:responsible_subject)
    @login_state = User::LoginState.new(@user)
  end

  test "a user without a password, identities or pending emails" do
    @user.update_columns(password_hash: nil)

    assert_not @login_state.password?
    assert_equal [], @login_state.identity_providers
    assert_nil @login_state.pending_verification
    assert_nil @login_state.pending_magic_link
    assert_nil @login_state.pending_password_reset
  end

  test "reads the login methods and pending emails of the user only" do
    insert "user_identities", user_id: @user.id, provider: "google_oauth2", uid: "g-1"
    insert "user_identities", user_id: @user.id, provider: "facebook", uid: "f-1"
    insert "user_identities", user_id: users(:two).id, provider: "apple", uid: "a-1"
    insert "user_verification_keys", id: @user.id, key: "v", requested_at: Time.utc(2026, 12, 1, 8), email_last_sent: Time.utc(2026, 12, 1, 9)
    insert "user_email_auth_keys", id: @user.id, key: "m", deadline: Time.utc(2026, 12, 2), email_last_sent: Time.utc(2026, 12, 1, 10)
    insert "user_password_reset_keys", id: users(:two).id, key: "p", deadline: Time.utc(2026, 12, 2), email_last_sent: Time.utc(2026, 12, 1)

    assert @login_state.password?
    assert_equal %w[facebook google_oauth2], @login_state.identity_providers
    assert_equal Time.utc(2026, 12, 1, 8), @login_state.pending_verification["requested_at"]
    assert_equal Time.utc(2026, 12, 1, 9), @login_state.pending_verification["email_last_sent"]
    assert_equal Time.utc(2026, 12, 2), @login_state.pending_magic_link["deadline"]
    assert_nil @login_state.pending_password_reset
  end

  test "only users who are not responsible subjects log in with a password" do
    assert_not @login_state.password_login?
    assert User::LoginState.new(users(:one)).password_login?
  end

  private

  def insert(table, **values)
    columns = values.keys.join(", ")
    User.connection.execute(User.sanitize_sql_array([ "INSERT INTO #{table} (#{columns}) VALUES (#{([ "?" ] * values.size).join(", ")})", *values.values ]))
  end
end
