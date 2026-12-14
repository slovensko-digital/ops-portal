require "application_system_test_case"

class Admin::ResponsibleSubjectsTest < ApplicationSystemTestCase
  setup do
    @admin = users(:one)
    @original_env = ENV.to_h.slice("ADMIN_EMAILS", "TRIAGE_ZAMMAD_PUBLIC_URL")
    ENV["ADMIN_EMAILS"] = @admin.email
  end

  teardown do
    ENV.update("ADMIN_EMAILS" => nil, "TRIAGE_ZAMMAD_PUBLIC_URL" => nil).update(@original_env)
  end

  test "admin filters responsible subjects by plan and state and inspects one" do
    ENV["TRIAGE_ZAMMAD_PUBLIC_URL"] = "https://triage.example.org/"
    responsible_subjects(:pro).update!(municipality: municipalities(:bratislava))
    users(:responsible_subject).update_columns(external_id: 77)
    login_as(@admin)

    visit admin_responsible_subjects_path

    assert_selector "h1", text: "Zodpovedné subjekty"
    assert_text "Nájdených: 4"

    select "PRO", from: "Plán"

    assert_text "Nájdených: 1"
    within("tbody") do
      assert_selector "tr", text: "Mesto Malacky Mesto Bratislava – PRO Aktívny"
      assert_link "4242", href: "https://triage.example.org/#manage/users/1/id%3A4242"
    end

    select "BASIC", from: "Plán"

    assert_text "Nájdených: 3"

    select "Archivovaný", from: "Stav"

    assert_text "Nájdených: 1"
    assert_selector "tbody tr", text: "Zrušený subjekt Iný subjekt – – BASIC Archivovaný – 0"
    assert_current_path "/admin/responsible_subjects?query=&type_id=&plan=basic&state=archived"

    click_button "Zrušiť filter"

    assert_text "Nájdených: 4"

    fill_in "Názov alebo e-mail", with: "mu stare"

    assert_current_path "/admin/responsible_subjects?query=mu+stare&type_id=&plan=&state="
    assert_text "Nájdených: 1"
    assert_selector "tbody tr", text: "MÚ Staré Mesto Mestská časť – – BASIC Aktívny – 5"

    click_link "MÚ Staré Mesto"

    assert_selector "h1", text: "MÚ Staré Mesto"
    assert_selector ".badge-basic", text: "BASIC"
    within("table.admin-counts") do
      assert_selector "tbody tr:first-child", text: "V riešení 2"
      assert_selector "tbody tr", text: "Zaslaný zodpovednému 1"
      assert_selector "tfoot tr", text: "Spolu 5"
    end
    within(:xpath, "//h2[text()='Používatelia portálu']/following-sibling::table[1]") do
      assert_selector "tr", text: "Mesto Nitra nitra@mesto.sk Zodpovedný subjekt MÚ Staré Mesto Overený 77"
      assert_link "77", href: "https://triage.example.org/#manage/users/1/id%3A77"
      click_link "Mesto Nitra"
    end

    assert_selector "h1", text: "Mesto Nitra"
  end

  test "admin filters responsible subjects by type" do
    login_as(@admin)

    visit admin_responsible_subjects_path

    select "Mestská časť", from: "Typ"

    assert_text "Nájdených: 1"
    assert_text "MÚ Staré Mesto"
  end
end
