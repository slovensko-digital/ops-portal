require "application_system_test_case"

class Admin::UsersTest < ApplicationSystemTestCase
  setup do
    @admin = users(:one)
    @original_env = ENV.to_h.slice("ADMIN_EMAILS", "TRIAGE_ZAMMAD_PUBLIC_URL")
    ENV["ADMIN_EMAILS"] = @admin.email
  end

  teardown do
    ENV.update("ADMIN_EMAILS" => nil, "TRIAGE_ZAMMAD_PUBLIC_URL" => nil).update(@original_env)
  end

  test "admin finds a responsible subject user and inspects their login" do
    rs_user = users(:responsible_subject)
    rs_user.update_columns(external_id: 77)
    ENV["TRIAGE_ZAMMAD_PUBLIC_URL"] = "https://triage.example.org/"
    User.connection.execute("INSERT INTO user_email_auth_keys (id, key, deadline, email_last_sent) VALUES (#{rs_user.id}, 'k', '2026-12-02 10:00', '2026-12-01 10:00')")
    User.connection.execute("INSERT INTO user_password_reset_keys (id, key, deadline, email_last_sent) VALUES (#{rs_user.id}, 'p', '2026-12-02 11:00', '2026-12-01 11:00')")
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
      assert_link "77", href: "https://triage.example.org/#manage/users/1/id%3A77"
    end

    click_link "Mesto Nitra"

    assert_selector "h1", text: "Mesto Nitra"
    assert_text "nitra@mesto.sk"
    assert_text "Nepoužitý prihlasovací odkaz"
    assert_text "platný do 2. 12. 2026"
    assert_text "nepoužíva sa (samospráva sa neprihlasuje heslom)"
    assert_no_text "nastavené"
    assert_text "Žiadosť o zmenu hesla"
    assert_text "1. 12. 2026 12:00, poslaný e-mail, že heslo nie je možné zmeniť"
    assert_no_text "Nepoužitá zmena hesla"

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

  test "admin pages through users with links to the first and the last page" do
    now = Time.current
    User.insert_all((1..150).map { |i| { type: "User::Citizen", email: "citizen-#{i}@example.org", uuid: SecureRandom.uuid, email_global_unsubscribe_token: SecureRandom.hex(16), created_at: now, updated_at: now } })
    login_as(@admin)

    visit admin_users_path

    assert_text "Nájdených: 155"
    assert_selector "nav.pagination", text: "1 … 4 Nasledujúca ›", normalize_ws: true

    click_link "Nasledujúca ›"

    assert_selector "nav.pagination", text: "‹ Predchádzajúca 1 2 … 4 Nasledujúca ›", normalize_ws: true
    assert_selector "nav.pagination [aria-current=page]", text: "2"

    within("nav.pagination") { click_link "4" }

    assert_selector "nav.pagination", text: "‹ Predchádzajúca 1 … 4", normalize_ws: true
    assert_no_link "Nasledujúca ›"
    assert_current_path "/admin/users?page=4"

    within("nav.pagination") { click_link "1" }

    assert_selector "nav.pagination", text: "1 … 4 Nasledujúca ›", normalize_ws: true
    assert_no_link "‹ Predchádzajúca"
  end

  test "users are not available to users who are not admins" do
    login_as(users(:two))

    visit admin_users_path

    assert_no_selector "h1", text: "Používatelia"
    assert_no_text "nitra@mesto.sk"
  end
end
