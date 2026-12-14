require "application_system_test_case"

class NearbyVerificationTest < ApplicationSystemTestCase
  test "searches for verification candidates using current location" do
    visit root_path
    page.execute_script <<~JS
      navigator.geolocation.getCurrentPosition = (success) => {
        success({ coords: { latitude: 0, longitude: 0 } })
      }
    JS

    click_on "Nájsť podnety na overenie"

    assert_current_path issues_path(na_overenie: "0,0")
    assert_text "nenašli podnety na overenie"
    click_on "Vybrať inú polohu"
    assert_current_path root_path
    assert_text "Chcem pomôcť v mojom okolí"
  end

  test "allows manual location selection when geolocation is denied" do
    visit root_path
    page.execute_script <<~JS
      navigator.geolocation.getCurrentPosition = (_success, error) => {
        error({ code: 1 })
      }
    JS

    click_on "Nájsť podnety na overenie"
    assert_text "Polohu sa nepodarilo zistiť."
    assert_button "Nájsť podnety na overenie", disabled: false

    click_on "Vybrať polohu na mape"
    assert_selector "[data-nearby-verification-target='map'].leaflet-container"
    assert_button "Vyhľadať v zvolenom okolí", disabled: true

    find("[data-nearby-verification-target='map']").click
    assert_text "Poloha je vybraná."
    click_on "Vyhľadať v zvolenom okolí"

    assert_current_path(/\A#{Regexp.escape(issues_path)}\?na_overenie=/)
    assert_selector "h1", text: "Nahlásené dopyty"
  end
end
