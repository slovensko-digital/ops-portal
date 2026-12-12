require "application_system_test_case"

class Admin::MunicipalitiesTest < ApplicationSystemTestCase
  setup do
    @admin = users(:one)
    @original_admin_emails = ENV["ADMIN_EMAILS"]
    ENV["ADMIN_EMAILS"] = @admin.email
  end

  teardown do
    ENV["ADMIN_EMAILS"] = @original_admin_emails
  end

  test "admin finds a municipality and inspects its responsible subjects and city parts" do
    banska_bystrica = municipalities(:banska_bystrica)
    responsible_subjects(:pro).update!(municipality: banska_bystrica)
    municipality_districts(:Radvaň).update!(active: false, archived: true)
    login_as(@admin)

    visit admin_municipalities_path

    assert_selector "h1", text: "Obce"
    assert_text "Nájdených: #{Municipality.count}"

    fill_in "Názov obce", with: "banska bystr"

    assert_current_path "/admin/municipalities?query=banska+bystr&district_id=&state="
    assert_text "Nájdených: 1"
    within("tbody") { assert_text "Banskobystrický kraj" }
    assert_no_text "Počet obyvateľov"

    click_link "Banská Bystrica"

    assert_selector "h1", text: "Banská Bystrica"
    within(:xpath, "//h2[text()='Zodpovedné subjekty']/following-sibling::table[1]") do
      assert_text "Mesto Malacky"
      assert_selector ".badge-pro", text: "PRO"
      assert_selector ".badge-active", text: "Aktívny"
    end
    within(:xpath, "//h2[text()='Mestské časti']/following-sibling::table[1]") do
      assert_selector "tr", text: "Radvaň Archivovaná"
      assert_selector "tr", text: "Centrum Aktívna"
    end

    click_link "Mesto Malacky"

    assert_selector "h1", text: "Mesto Malacky"
  end

  test "admin filters municipalities by kraj and state" do
    municipalities(:Vinodol).update!(active: false, archived: true)
    login_as(@admin)

    visit admin_municipalities_path

    select "Archivovaná", from: "Stav"

    assert_text "Nájdených: 1"
    assert_selector "tbody tr", text: "Vinodol Nitriansky kraj Archivovaná"

    select "Bratislavský kraj", from: "Kraj"

    assert_text "Nájdených: 0"

    select "Všetky", from: "Kraj"

    assert_text "Nájdených: 1"

    select "Aktívna na starom portáli", from: "Stav"

    assert_no_text "Vinodol"

    fill_in "Názov obce", with: "zeliez"

    assert_current_path "/admin/municipalities?query=zeliez&district_id=&state=old_portal"
    assert_text "Nájdených: 1"
    assert_selector "tbody tr", text: "Želiezovce – Aktívna na starom portáli"
    assert_no_selector "turbo-frame[busy]"

    click_button "Zrušiť filter"

    assert_text "Nájdených: #{Municipality.count}"
    assert_select "Stav", selected: "Všetky"
    assert_field "Názov obce", with: ""

    select "Banskobystrický kraj", from: "Kraj"

    assert_text "Nájdených: #{Municipality.where(district: districts(:bb_kraj)).count}"
    assert_selector "tbody tr", text: "Banská Bystrica Banskobystrický kraj Aktívna"
    assert_no_text "Vinodol"
  end

  test "admin creates an inactive municipality" do
    login_as(@admin)

    visit admin_municipalities_path
    click_link "Nová obec"

    assert_selector "h1", text: "Nová obec"
    fill_in "Názov", with: " Nižná "
    select "Žilinský kraj", from: "Kraj"
    fill_in "Aliasy", with: "nizna, Nižná, "
    click_button "Vytvoriť obec"

    assert_text "Obec Nižná bola vytvorená. Spárujte ju s jej hranicou na mape."
    assert_selector "h1", text: "Nižná"
    assert_selector "dd", text: "Neaktívna"

    municipality = Municipality.find_by!(name: "Nižná")
    assert_equal districts(:za_kraj), municipality.district
    assert_equal [ "nizna", "Nižná" ], municipality.aliases
    assert_not municipality.active?
  end

  test "admin cannot create a municipality named like another one in the same kraj" do
    login_as(@admin)

    visit new_admin_municipality_path

    fill_in "Názov", with: "rajec"
    select "Žilinský kraj", from: "Kraj"
    fill_in "Aliasy", with: "rajec-2, Rajec"
    click_button "Vytvoriť obec"

    assert_text "Názov už má iná obec v tomto kraji"
    assert_text "Aliasy Rajec už má iná obec"
    assert_field "Aliasy", with: "rajec-2, Rajec"
    assert_equal 1, Municipality.where(name: "Rajec").count
  end

  test "municipalities are not available to users who are not admins" do
    login_as(users(:two))

    visit admin_municipalities_path

    assert_no_selector "h1", text: "Obce"
  end
end
