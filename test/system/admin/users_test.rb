require "application_system_test_case"

class Admin::UsersTest < ApplicationSystemTestCase
  setup do
    @admin = users(:one)
    @original_admin_emails = ENV["ADMIN_EMAILS"]
    ENV["ADMIN_EMAILS"] = @admin.email
  end

  teardown do
    ENV["ADMIN_EMAILS"] = @original_admin_emails
  end

  test "admin finds a responsible subject user and inspects their login" do
    rs_user = users(:responsible_subject)
    rs_user.update_columns(external_id: 77)
    User.connection.execute("INSERT INTO user_email_auth_keys (id, key, deadline, email_last_sent) VALUES (#{rs_user.id}, 'k', '2026-12-02 10:00', '2026-12-01 10:00')")
    login_as(@admin)

    visit admin_users_path

    assert_selector "h1", text: "Používatelia"
    assert_text "Nájdených: 5"

    fill_in "E-mail, meno alebo zodpovedný subjekt", with: "mu stare"

    assert_text "Nájdených: 1"
    within("tbody") do
      assert_text "nitra@mesto.sk"
      assert_text "Zodpovedný subjekt"
      assert_text "MÚ Staré Mesto"
      assert_text "77"
    end

    click_link "Mesto Nitra"

    assert_selector "h1", text: "Mesto Nitra"
    assert_text "nitra@mesto.sk"
    assert_text "Nepoužitý prihlasovací odkaz"
    assert_text "platný do 2. 12. 2026"

    go_back

    assert_text "Nájdených: 1"
    assert_field "E-mail, meno alebo zodpovedný subjekt", with: "mu stare", focused: true
    assert_equal [ 8, 8 ], evaluate_script("[document.activeElement.selectionStart, document.activeElement.selectionEnd]")
  end

  test "admin filters users by type, status and the banned flag" do
    users(:two).update_columns(status: User.statuses[:unverified])
    users(:non_full_access).update_columns(banned: true)
    login_as(@admin)

    visit admin_users_path

    select "Neoverený e-mail", from: "Stav"

    assert_text "Nájdených: 1"
    assert_text "brian@queen.com"

    click_button "Zrušiť filter"

    assert_text "Nájdených: 5"
    assert_select "Stav", selected: "Všetky"

    select "Áno", from: "Zablokovaný"

    assert_text "Nájdených: 1"
    assert_text "jozef@test.com"
    assert_selector ".badge-banned", text: "Zablokovaný"

    select "Zodpovedný subjekt", from: "Typ"

    assert_text "Nájdených: 0"

    select "Všetci", from: "Zablokovaný"

    assert_text "Nájdených: 1"
    assert_text "nitra@mesto.sk"
    assert_current_path "/admin/users?query=&type=User%3A%3AResponsibleSubject&status=&banned="
  end

  test "users are not available to users who are not admins" do
    login_as(users(:two))

    visit admin_users_path

    assert_no_selector "h1", text: "Používatelia"
    assert_no_text "nitra@mesto.sk"
  end
end
