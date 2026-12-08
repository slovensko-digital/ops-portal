# What the admin needs to see when a user says they cannot log in: which login methods the account has and which
# Rodauth emails (account verification, magic link, password reset) are still waiting to be used. Rodauth keeps
# these in its own tables, keyed by the user id, and deletes a row once its link is used.
class User::LoginState
  def initialize(user)
    @user = user
  end

  def password?
    @user.password_hash.present?
  end

  # RS users cannot log in with a password: the login refuses it, and a password reset request gets an email that
  # the password can't be changed instead of a reset link. Their password hash is the random one they were created
  # with, and their reset key only throttles repeated requests.
  def password_login?
    !@user.is_a?(User::ResponsibleSubject)
  end

  def identity_providers
    User.connection.select_values(sql("SELECT provider FROM user_identities WHERE user_id = ? ORDER BY provider"))
  end

  def pending_verification
    User.connection.select_one(sql("SELECT requested_at, email_last_sent FROM user_verification_keys WHERE id = ?"))
  end

  def pending_magic_link
    User.connection.select_one(sql("SELECT deadline, email_last_sent FROM user_email_auth_keys WHERE id = ?"))
  end

  def pending_password_reset
    User.connection.select_one(sql("SELECT deadline, email_last_sent FROM user_password_reset_keys WHERE id = ?"))
  end

  private

  def sql(query)
    User.sanitize_sql_array([ query, @user.id ])
  end
end
