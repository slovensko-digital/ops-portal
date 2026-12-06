require "test_helper"

class Api::V1::Opsi::IssuesControllerTest < ActionDispatch::IntegrationTest
  TOKEN = "test-opsi-api-token".freeze

  test "request without token is unauthorized" do
    get api_v1_opsi_issue_url(issues(:sent_to_responsible))

    assert_response :unauthorized
  end

  test "wrong token is unauthorized" do
    get api_v1_opsi_issue_url(issues(:sent_to_responsible)), headers: auth("not-the-token")

    assert_response :unauthorized
  end

  test "unset OPSI_API_TOKEN lets nobody in" do
    with_env("OPSI_API_TOKEN" => nil) do
      get api_v1_opsi_issue_url(issues(:sent_to_responsible)), headers: auth("")

      assert_response :unauthorized
    end
  end

  test "returns the basic facts about an issue" do
    issue = issues(:sent_to_responsible)

    get api_v1_opsi_issue_url(issue), headers: auth

    assert_response :success
    body = response.parsed_body
    assert_equal issue.id, body["id"]
    assert_equal "http://localhost:3000/dopyty/#{issue.id}", body["url"]
    assert_equal "Rozbitý chodník pred školou", body["title"]
    assert_equal({ "key" => "sent_to_responsible", "name" => issue.state.name }, body["state"])
    assert_equal "MÚ Staré Mesto", body["responsible_subject"]
    assert_equal issue.municipality.name, body["municipality"]
    assert_equal "resolution", body["process"]
    assert_equal true, body["public"]
    assert_equal 601, body["resolution_identifier"]
  end

  test "returns issues that are not public" do
    issue = issues(:one)

    get api_v1_opsi_issue_url(issue), headers: auth

    assert_response :success
    assert_equal false, response.parsed_body["public"]
    assert_equal false, response.parsed_body["archived"]
    assert_nil response.parsed_body["responsible_subject"]
    assert_equal "waiting", response.parsed_body.dig("state", "key")
  end

  test "leaves out personal data" do
    issue = issues(:sent_to_responsible)

    get api_v1_opsi_issue_url(issue), headers: auth

    body = response.parsed_body
    assert_empty body.keys & %w[author description address_street address_house_number latitude longitude photos activities comments]
    assert_not_includes response.body, issue.description
    assert_not_includes response.body, issue.author.display_name
    assert_not_includes response.body, issue.author.email
  end

  test "unknown issue is not found" do
    get api_v1_opsi_issue_url(id: 0), headers: auth

    assert_response :not_found
  end

  private

  def auth(token = TOKEN)
    { "Authorization" => ActionController::HttpAuthentication::Token.encode_credentials(token) }
  end
end
