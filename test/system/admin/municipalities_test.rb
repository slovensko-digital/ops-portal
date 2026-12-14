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

  test "admin sees an archived municipality's issues by the state they had and how many to import into Triage" do
    vinodol = municipalities(:Vinodol)
    vinodol.update!(active: false, archived: true)
    archived = { municipality_id: vinodol.id, state_id: issues_states(:archived).id, triage_external_id: nil, resolution_external_id: nil }
    issues(:one).update_columns(archived_state_id: issues_states(:resolved).id, created_at: Time.zone.local(2021, 3, 1), **archived)
    # created before 2020, not imported
    issues(:two).update_columns(archived_state_id: issues_states(:resolved).id, created_at: Time.zone.local(2019, 6, 1), **archived)
    issues(:legacy1).update_columns(archived_state_id: issues_states(:waiting).id, created_at: Time.zone.local(2024, 1, 1), **archived)
    login_as(@admin)

    visit admin_municipalities_path
    select "Archivovaná", from: "Stav"

    # the filtered list has loaded, a click before it loads is lost when the list reloads
    assert_current_path "/admin/municipalities?query=&district_id=&state=archived"
    assert_selector "tbody tr", text: "Vinodol Nitriansky kraj Archivovaná nie 3"

    click_link "Vinodol"

    assert_selector "dl", text: /Podnety\s+3/
    assert_text "Pred aktiváciou obce treba do Triage importovať tie, ktoré vznikli od 1. 1. 2020 a v Triage ešte nie sú."
    within("table.admin-counts") do
      assert_selector "thead tr", text: "Pôvodný stav Podnety Na import do Triage"
      assert_selector "tbody tr", text: "Vyriešený 2 1"
      assert_selector "tbody tr", text: "Čakajúci 1 1"
      assert_selector "tfoot tr", text: "Spolu 3 2"
    end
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
    stub_nominatim_search(file_fixture("webmock/nominatim/nizna-search.json").read)
    login_as(@admin)

    visit admin_municipalities_path
    click_link "Pridať obec"

    assert_selector "h1", text: "Nová obec"
    # the name suggests the municipalities of that name on the map
    fill_in "Názov", with: " Nižná "

    within(".admin-location-results") do
      assert_selector "button", count: 3
      # its village node, at the same place as its boundary, is left out
      assert_no_button "Nižná, okres Tvrdošín, Žilinský kraj, 027 43, Slovensko"
    end
    assert_selector ".admin-location-map path.leaflet-interactive", count: 3

    # a click elsewhere closes them, the name focused again opens them
    find("h1").click
    assert_no_selector ".admin-location-results"
    find_field("Názov").click
    within(".admin-location-results") { click_button "Nižná, okres Tvrdošín, Žilinský kraj, Slovensko" }

    assert_no_selector ".admin-location-results"
    # in the middle of the map, though the center of Nižná lies off the middle of its bounds
    assert_picked_point_in_middle_of_map
    assert_field "Zemepisná šírka", with: "49.3108177"
    assert_field "Zemepisná dĺžka", with: "19.5211633"

    # the suggestions opened again and closed without a pick leave the picked location on the map
    find_field("Názov").click
    assert_selector ".admin-location-map path.leaflet-interactive", count: 4
    find("h1").click
    assert_no_selector ".admin-location-results"
    assert_picked_point_in_middle_of_map
    assert_field "Zemepisná šírka", with: "49.3108177"

    select "Žilinský kraj", from: "Kraj"
    # the name fills its aliases until the admin changes them
    assert_field "Aliasy", with: "nizna"
    fill_in "Aliasy", with: "nizna, nizna-tvrdosin, "
    fill_in "Názov", with: "Nižná"
    find("h1").click
    assert_field "Aliasy", with: "nizna, nizna-tvrdosin, "
    click_button "Vytvoriť obec"

    assert_text "Obec bola vytvorená."
    assert_selector "h1", text: "Nižná"
    assert_selector "dd", text: "Neaktívna"
    assert_selector "dd", text: "49.3108177, 19.5211633"
    # its location as a point on the map
    assert_selector "[data-controller=municipality-point] path.leaflet-interactive", count: 1

    municipality = Municipality.find_by!(name: "Nižná")
    assert_equal districts(:za_kraj), municipality.district
    assert_equal [ "nizna", "nizna-tvrdosin" ], municipality.aliases
    assert_equal 49.3108177, municipality.latitude
    assert_equal 19.5211633, municipality.longitude
    assert_not municipality.active?
  end

  test "admin edits an inactive municipality" do
    vinodol = municipalities(:Vinodol)
    vinodol.update!(active: false)
    stub_nominatim_search("[]")
    login_as(@admin)

    visit admin_municipality_path(vinodol)
    click_link "Upraviť"

    assert_selector "h1", text: "Upraviť obec Vinodol"
    assert_field "Zemepisná šírka", with: "48.1892167"
    assert_selector ".admin-location-map path.leaflet-interactive", count: 1
    fill_in "Názov", with: "Vinodol nad Nitrou"
    # links to the old portal use its aliases, they do not follow its name
    assert_field "Aliasy", with: "vinodol, Vinodol"
    select "Žilinský kraj", from: "Kraj"
    fill_in "Aliasy", with: "vinodol, vinodol-nad-nitrou"
    click_button "Uložiť zmeny"

    assert_text "Obec bola upravená."
    assert_selector "h1", text: "Vinodol nad Nitrou"
    vinodol.reload
    assert_equal "Vinodol nad Nitrou", vinodol.name
    assert_equal districts(:za_kraj), vinodol.district
    assert_equal [ "vinodol", "vinodol-nad-nitrou" ], vinodol.aliases
    assert_equal 48.1892167, vinodol.latitude
    assert_not vinodol.active?
  end

  test "admin opens a municipality's boundary on the map" do
    login_as(@admin)

    visit admin_municipality_path(municipalities(:bratislava))
    click_link "na mape"

    # selected, as when clicked on the map
    assert_selector "path.boundary-#{municipality_boundaries(:bratislava).id}.selected-boundary"
    within("aside") { assert_selector "h2", text: "Bratislava" }
  end

  test "a municipality with only its city parts' boundaries is mapped on the map" do
    municipality_boundaries(:bratislava).destroy!
    login_as(@admin)

    visit admin_municipality_path(municipalities(:bratislava))

    assert_link "Spárovať na mape"
    assert_no_link "na mape", exact: true
  end

  test "admin opens the boundary at the location of a municipality without a boundary to map it" do
    vinodol = municipalities(:Vinodol)
    boundary = municipality_boundaries(:unmatched_municipality)
    vinodol.update!(latitude: 48.5, longitude: 17.5)
    login_as(@admin)

    visit admin_municipality_path(vinodol)
    click_link "Spárovať na mape"

    assert_selector "path.boundary-#{boundary.id}.selected-boundary"
    within "aside" do
      assert_selector "h2", text: "Nespárovaná hranica"
      click_on "Spárovať"
    end
    within("dialog[open]") { assert_field "Vinodol" }
  end

  test "admin fixes the location of an active municipality, found by its name, which stays" do
    vinodol = municipalities(:Vinodol)
    stub_nominatim_search(file_fixture("webmock/nominatim/vinodol-search.json").read)
    login_as(@admin)

    visit edit_admin_municipality_path(vinodol)

    assert_field "Názov", with: "Vinodol", readonly: true
    assert_text "Názov aktívnej obce sa nedá zmeniť, Triage podľa neho hľadá jej skupinu."
    assert_field "Zemepisná šírka", with: "48.1892167"
    # the name focused suggests the municipality on the map, as when creating one
    find_field("Názov").click
    within(".admin-location-results") { click_button "Vinodol, okres Nitra, Nitriansky kraj, 951 06, Slovensko" }
    assert_picked_point_in_middle_of_map
    assert_field "Zemepisná šírka", with: "48.1860691"
    assert_field "Zemepisná dĺžka", with: "18.2062895"
    click_button "Uložiť zmeny"

    assert_text "Obec bola upravená."
    assert_selector "dd", text: "48.1860691, 18.2062895"
    vinodol.reload
    assert_equal "Vinodol", vinodol.name
    assert_equal 48.1860691, vinodol.latitude
    assert_equal 18.2062895, vinodol.longitude
  end

  test "the name of a new municipality fills its aliases with its URL slug" do
    stub_nominatim_search("[]")
    login_as(@admin)

    visit new_admin_municipality_path
    fill_in "Názov", with: "Vysoké Tatry"

    assert_field "Aliasy", with: "vysoke-tatry"
  end

  test "admin is told when the search for the municipality on the map fails" do
    stub_request(:get, "https://nominatim.openstreetmap.org/search").with(query: hash_including({})).to_return(status: 503)
    login_as(@admin)

    visit new_admin_municipality_path
    fill_in "Názov", with: "Nižná"

    assert_text "Hľadanie obce na mape zlyhalo, kliknite na mape na jej stred."
    assert_field "Zemepisná šírka", with: ""
  end

  test "admin cannot create a municipality named like another one in the same kraj" do
    stub_nominatim_search("[]")
    login_as(@admin)

    visit new_admin_municipality_path

    fill_in "Názov", with: "rajec"
    assert_text "Na mape sa nenašla obec s týmto názvom, kliknite na mape na jej stred."
    select "Žilinský kraj", from: "Kraj"
    fill_in "Aliasy", with: "rajec-2, Rajec"
    find(".admin-location-map").click
    latitude = find_field("Zemepisná šírka").value
    click_button "Vytvoriť obec"

    assert_text "Názov už má iná obec v tomto kraji"
    assert_text "Aliasy Rajec už má iná obec"
    assert_field "Aliasy", with: "rajec-2, Rajec"
    assert_field "Zemepisná šírka", with: latitude
    assert_equal 1, Municipality.where(name: "Rajec").count
  end

  test "municipalities are not available to users who are not admins" do
    login_as(users(:two))

    visit admin_municipalities_path

    assert_no_selector "h1", text: "Obce"
  end

  private

  def assert_picked_point_in_middle_of_map
    assert_selector ".admin-location-map path.leaflet-interactive", count: 1
    offset = evaluate_script(<<~JS)
      (() => {
        const map = document.querySelector(".admin-location-map").getBoundingClientRect();
        const point = document.querySelector(".admin-location-map path.leaflet-interactive").getBoundingClientRect();
        return Math.hypot(point.x + point.width / 2 - (map.x + map.width / 2), point.y + point.height / 2 - (map.y + map.height / 2));
      })()
    JS
    assert_operator offset, :<, 3, "the picked point is #{offset.round} px off the middle of the map"
  end

  def stub_nominatim_search(body)
    stub_request(:get, "https://nominatim.openstreetmap.org/search")
      .with(query: hash_including(countrycodes: "sk"))
      .to_return(body:, headers: { "Content-Type" => "application/json" })
  end
end
