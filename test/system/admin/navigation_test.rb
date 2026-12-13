require "application_system_test_case"

class Admin::NavigationTest < ApplicationSystemTestCase
  setup do
    @admin = users(:one)
    @original_admin_emails = ENV["ADMIN_EMAILS"]
    ENV["ADMIN_EMAILS"] = @admin.email

    Rails.cache.delete("gemini/models")
    stub_request(:get, Ai::GeminiPrice::SOURCE_URL).to_return(body: file_fixture("webmock/litellm/model_prices.json").read)
    stub_request(:get, %r{generativelanguage\.googleapis\.com/v1beta/models\?}).to_return(
      body: file_fixture("webmock/gemini/models.json").read,
      headers: { "Content-Type" => "application/json" }
    )
  end

  teardown do
    ENV["ADMIN_EMAILS"] = @original_admin_emails
    WebMock.reset!
  end

  test "admin opens a section from a tile on the admin home page and returns from the top bar" do
    login_as(@admin)

    visit "/admin"
    assert_selector "h1", text: "Admin"
    within("nav[aria-label=Admin]") { assert_selector "a[aria-current=page]", count: 1, text: "Admin" }
    within(".admin-tiles") do
      assert_selector ".admin-tile", count: 6
      assert_link "GoodJob", href: "/admin/good_job/"
      click_link "Hranice obcí"
    end

    assert_selector "h1", text: "Hranice obcí a mestských častí"
    within("nav[aria-label=Admin]") { click_link "Admin" }

    within(".admin-tiles") { click_link "Úprava promptov" }
    assert_selector "h1", text: "Úprava promptu: Kontroly podnetu"
    within("nav[aria-label=Admin]") { click_link "Admin" }

    within(".admin-tiles") { click_link "Používatelia" }
    assert_selector "h1", text: "Používatelia"
    within("nav[aria-label=Admin]") { click_link "Admin" }

    within(".admin-tiles") { click_link "Obce" }
    assert_selector "h1", text: "Obce"
    within("nav[aria-label=Admin]") do
      assert_selector "a[aria-current=page]", count: 1, text: "Obce"
      click_link "Zodpovedné subjekty"
    end

    assert_selector "h1", text: "Zodpovedné subjekty"
  end

  test "admin moves between the admin sections from the top bar" do
    login_as(@admin)

    visit admin_municipality_boundaries_path
    within("nav[aria-label=Admin]") do
      assert_selector "a[aria-current=page]", count: 1, text: "Hranice obcí"
      click_link "Úprava promptov"
    end

    assert_selector "h1", text: "Úprava promptu: Kontroly podnetu"
    within("nav[aria-label=Admin]") do
      assert_selector "a[aria-current=page]", count: 1, text: "Úprava promptov"
      click_link "Hranice obcí"
    end

    assert_selector "h1", text: "Hranice obcí a mestských častí"
    within("nav[aria-label=Admin]") do
      assert_link "GoodJob", href: "/admin/good_job/"
      click_link "Späť na portál"
    end
    assert_current_path root_path
  end
end
