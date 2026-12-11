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
    banska_bystrica.users << users(:responsible_subject)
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

    within(:xpath, "//h2[text()='Používatelia']/following-sibling::table[1]") do
      assert_selector "tr", text: "nitra@mesto.sk Mesto Nitra Zodpovedný subjekt Overený"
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

    click_button "Zrušiť filter"

    assert_text "Nájdených: #{Municipality.count}"
    assert_select "Stav", selected: "Všetky"
    assert_field "Názov obce", with: ""

    select "Banskobystrický kraj", from: "Kraj"

    assert_text "Nájdených: #{Municipality.where(district: districts(:bb_kraj)).count}"
    assert_selector "tbody tr", text: "Banská Bystrica Banskobystrický kraj Aktívna"
    assert_no_text "Vinodol"
  end

  test "municipalities are not available to users who are not admins" do
    login_as(users(:two))

    visit admin_municipalities_path

    assert_no_selector "h1", text: "Obce"
  end
end
