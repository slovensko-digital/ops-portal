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
    issues(:one).update_columns(municipality_district_id: stare_mesto.id)
    issues(:two).update_columns(municipality_district_id: stare_mesto.id)
    login_as(@admin)

    visit admin_municipality_path(bratislava)

    within(:xpath, "//h2[text()='Mestské časti']/following-sibling::table[1]") do
      assert_selector "tr", text: "Staré Mesto Aktívna MÚ Staré Mesto 2"
      assert_selector "tr", text: "Ružinov Aktívna – 0"
      click_link "Staré Mesto"
    end

    assert_selector "h1", text: "Staré Mesto"
    assert_current_path admin_municipality_municipality_district_path(bratislava, stare_mesto)
    within("nav[aria-label=Admin]") { assert_selector "a[aria-current=page]", count: 1, text: "Obce" }
    assert_selector "table tr", text: "MÚ Staré Mesto Mestská časť Staré Mesto BASIC Aktívny 5"
    assert_no_selector "h2", text: "Používatelia"
    # active, by the state the issues are in, nothing to import
    within("table.admin-counts") do
      assert_selector "tbody tr", text: "Čakajúci 1"
      assert_selector "tbody tr", text: "V riešení 1"
      assert_selector "tfoot tr", text: "Spolu 2"
      assert_no_text "Na import do Triage"
    end

    within("nav[aria-label=Omrvinky]") { click_link "Bratislava" }
    click_link "Ružinov"

    assert_text "Nemá vlastný zodpovedný subjekt, patrí pod zodpovedné subjekty obce Bratislava."
    assert_text "Nemá žiadne podnety."

    within("nav[aria-label=Omrvinky]") { click_link "Obce" }

    assert_selector "h1", text: "Obce"
  end

  test "admin sees a city part's location on the map, when it has one" do
    bratislava = municipalities(:bratislava)
    municipality_districts(:stare_mesto_ba).update!(latitude: 48.144, longitude: 17.109)
    login_as(@admin)

    visit admin_municipality_municipality_district_path(bratislava, municipality_districts(:stare_mesto_ba))

    assert_selector "dd", text: "48.144, 17.109"
    assert_selector "[data-controller=municipality-point] path.leaflet-interactive", count: 1

    visit admin_municipality_municipality_district_path(bratislava, municipality_districts(:Ružinov))

    assert_text "Mestská časť nemá polohu."
    assert_no_selector "[data-controller=municipality-point]"
  end

  test "admin opens a city part's boundary on the map" do
    bratislava = municipalities(:bratislava)
    login_as(@admin)

    visit admin_municipality_municipality_district_path(bratislava, municipality_districts(:stare_mesto_ba))
    click_link "na mape"

    # selected, as when clicked on the map
    assert_selector "path.boundary-#{municipality_boundaries(:stare_mesto).id}.selected-boundary"
    within("aside") { assert_selector "h2", text: "Staré Mesto" }
  end

  test "admin opens the boundary at the location of a city part without a boundary to map it" do
    bratislava = municipalities(:bratislava)
    vrakuna = municipality_districts(:Vrakuňa)
    boundary = municipality_boundaries(:bratislava_unmatched_district)
    vrakuna.update!(latitude: 48.08, longitude: 17.15)
    login_as(@admin)

    visit admin_municipality_municipality_district_path(bratislava, vrakuna)
    click_link "Spárovať na mape"

    assert_selector "path.boundary-#{boundary.id}.selected-boundary"
    within "aside" do
      # the city part boundary of Bratislava, not mapped to a city part yet
      assert_selector "dl", text: /Typ\s+Mestská časť\s+Spárovaná\s+nie/
      click_on "Spárovať"
    end
    within("dialog[open]") { assert_field "Vrakuňa" }
  end

  test "a city part is found only under its own municipality" do
    login_as(@admin)

    visit admin_municipality_municipality_district_path(municipalities(:banska_bystrica), municipality_districts(:stare_mesto_ba))

    assert_no_selector "h1", text: "Staré Mesto"
  end
end
