require "test_helper"

class RodauthMailerTest < ActionMailer::TestCase
  test "reset_password_not_available tells a responsible subject to log in via email" do
    user = users(:responsible_subject)

    mail = RodauthMailer.reset_password_not_available(nil, user.id)

    assert_equal [ user.email ], mail.to
    assert_equal "Odkaz pre starostu | Zmena hesla", mail.subject
    assert_includes mail.body.encoded, "Heslo k Vášmu účtu nie je možné zmeniť, pretože účet je účtom samosprávy."
    assert_includes mail.body.encoded, "/email-auth-request?force_rs_login&amp;email=nitra%40mesto.sk"
  end
end
