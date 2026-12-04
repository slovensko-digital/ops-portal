require "application_system_test_case"

class Admin::NavigationTest < ApplicationSystemTestCase
  setup do
    @admin = users(:one)
    @original_admin_emails = ENV["ADMIN_EMAILS"]
    ENV["ADMIN_EMAILS"] = @admin.email

    Rails.cache.delete("gemini/models")
    stub_request(:get, %r{generativelanguage\.googleapis\.com/v1beta/models\?}).to_return(
      body: file_fixture("webmock/gemini/models.json").read,
      headers: { "Content-Type" => "application/json" }
    )
  end

  teardown do
    ENV["ADMIN_EMAILS"] = @original_admin_emails
    WebMock.reset!
  end

  test "admin moves between the admin sections from the top bar" do
    login_as(@admin)

    visit admin_municipality_boundaries_path
    within("nav[aria-label=Admin]") do
      assert_selector "a[aria-current=page]", count: 1, text: "Hranice obcí"
      click_link "Testovanie promptu"
    end

    assert_selector "h1", text: "Testovanie promptu na kontrolu podnetov"
    within("nav[aria-label=Admin]") do
      assert_selector "a[aria-current=page]", count: 1, text: "Testovanie promptu"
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
