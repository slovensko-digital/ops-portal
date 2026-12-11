require "application_system_test_case"

class Admin::MunicipalityDistrictsTest < ApplicationSystemTestCase
  setup do
    @admin = users(:one)
    @original_admin_emails = ENV["ADMIN_EMAILS"]
    ENV["ADMIN_EMAILS"] = @admin.email
  end

  teardown do
    ENV["ADMIN_EMAILS"] = @original_admin_emails
  end

  test "admin opens a city part from its municipality and goes back through the breadcrumbs" do
    bratislava = municipalities(:bratislava)
    stare_mesto = municipality_districts(:stare_mesto_ba)
    responsible_subjects(:one).update!(municipality: bratislava, municipality_district: stare_mesto)
    stare_mesto.users << users(:responsible_subject)
    login_as(@admin)

    visit admin_municipality_path(bratislava)

    within(:xpath, "//h2[text()='Mestské časti']/following-sibling::table[1]") do
      assert_selector "tr", text: "Staré Mesto Aktívna MÚ Staré Mesto"
      assert_selector "tr", text: "Ružinov Aktívna –"
      click_link "Staré Mesto"
    end

    assert_selector "h1", text: "Staré Mesto"
    assert_current_path admin_municipality_municipality_district_path(bratislava, stare_mesto)
    within("nav[aria-label=Admin]") { assert_selector "a[aria-current=page]", count: 1, text: "Obce" }
    assert_selector "table tr", text: "MÚ Staré Mesto Mestská časť Staré Mesto BASIC Aktívny"
    within(:xpath, "//h2[text()='Používatelia']/following-sibling::table[1]") do
      assert_selector "tr", text: "nitra@mesto.sk Mesto Nitra Zodpovedný subjekt Overený"
    end

    within("nav[aria-label=Omrvinky]") { click_link "Bratislava" }
    click_link "Ružinov"

    assert_text "Nemá vlastný zodpovedný subjekt, patrí pod zodpovedné subjekty obce Bratislava."

    within("nav[aria-label=Omrvinky]") { click_link "Obce" }

    assert_selector "h1", text: "Obce"
  end

  test "a city part is found only under its own municipality" do
    login_as(@admin)

    visit admin_municipality_municipality_district_path(municipalities(:banska_bystrica), municipality_districts(:stare_mesto_ba))

    assert_no_selector "h1", text: "Staré Mesto"
  end
end
