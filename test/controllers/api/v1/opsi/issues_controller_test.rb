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

  test "links to the issue's tickets in Triage" do
    get api_v1_opsi_issue_url(issues(:sent_to_responsible)), headers: auth

    assert_equal(
      {
        "triage_ticket" => { "id" => 501, "api" => "https://example.org/api/v1/opsi/tickets/501" },
        "resolution_ticket" => { "id" => 601, "api" => "https://example.org/api/v1/opsi/tickets/601" }
      },
      response.parsed_body["links"]
    )
  end

  test "links to no ticket before the issue reaches Triage" do
    get api_v1_opsi_issue_url(issues(:without_triage_external_id)), headers: auth

    assert_equal({}, response.parsed_body["links"])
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
    assert_empty body.keys & %w[author description address_street address_house_number latitude longitude photos comments]
    assert_not_includes response.body, issue.description
    assert_not_includes response.body, issue.author.display_name
    assert_not_includes response.body, issue.author.email
  end

  test "lists the activities with their state and without their text" do
    issue = issues(:sent_to_responsible)
    long = "Chodník je stále rozbitý, " * 10
    comment = Issues::UserComment.create!(text: long, user_author: users(:one), ai_evaluation: {}, activity: issue.comment_activities.create!)
    hidden = Issues::UserComment.create!(
      text: "Nevhodný komentár", user_author: users(:one), hidden: true,
      ai_evaluation: { "overall_score" => 0.95, "insulting" => 0.9 }, activity: issue.comment_activities.create!
    )
    reply = Issues::ResponsibleSubjectComment.create!(
      text: "Opravíme na jar.", responsible_subject_author: responsible_subjects(:one), triage_external_id: 77,
      activity: issue.comment_activities.create!
    )
    update = Issues::Update.new(text: "Už je opravené.", author: users(:one), resolves_issue: true)
    update.build_activity(issue: issue, type: Issues::UpdateActivity)
    update.save!

    get api_v1_opsi_issue_url(issue), headers: auth

    assert_response :success
    activities = response.parsed_body["activities"].index_by { |a| a["id"] }

    assert_equal "user_comment", activities[comment.activity_id]["kind"]
    assert_equal({ "type" => "user", "id" => users(:one).id }, activities[comment.activity_id]["author"])
    assert_empty activities[comment.activity_id].keys & %w[text text_length]
    assert_equal true, activities[comment.activity_id]["public"]
    assert_nil activities[comment.activity_id]["triage_identifier"]

    assert_equal [ false, true, true, "urážky" ], activities[hidden.activity_id].values_at("public", "hidden", "auto_hidden", "hidden_reason")

    assert_equal "responsible_subject_comment", activities[reply.activity_id]["kind"]
    assert_equal({ "type" => "responsible_subject", "id" => responsible_subjects(:one).id }, activities[reply.activity_id]["author"])
    assert_equal 77, activities[reply.activity_id]["triage_identifier"]

    assert_equal "update", activities[update.activity_id]["kind"]
    assert_equal [ "pending", false, true, false ], activities[update.activity_id].values_at("verification_status", "published", "resolves_issue", "public")
    [ "Chodník je stále rozbitý", "Nevhodný komentár", "Opravíme na jar.", "Už je opravené." ].each { |text| assert_not_includes response.body, text }
  end

  test "lists a referral, a private comment and a legacy communication" do
    issue = issues(:sent_to_responsible)
    change = Issues::ResponsibleSubjectChange.create!(
      text: "Patrí to BVS.", responsible_subject_author: responsible_subjects(:one), responsible_subject: responsible_subjects(:two),
      activity: Issues::ResponsibleSubjectChangeActivity.new(issue: issue)
    )
    private_comment = Issues::UserPrivateComment.create!(text: "Doplnenie", user_author: users(:one), ai_evaluation: {}, activity: issue.comment_activities.create!)
    legacy = Legacy::Issues::AgentInternalCommunication.create!(
      text: "Interná správa", activity: Legacy::Issues::CommunicationActivity.new(issue: issue)
    )

    get api_v1_opsi_issue_url(issue), headers: auth

    activities = response.parsed_body["activities"].index_by { |a| a["id"] }
    assert_equal [ "responsible_subject_change", "reassignment", "BVS" ], activities[change.activity_id].values_at("kind", "change_type", "responsible_subject")
    assert_equal [ "user_private_comment", false ], activities[private_comment.activity_id].values_at("kind", "public")
    assert_equal [ "legacy_agent_internal_communication", nil ], activities[legacy.activity_id].values_at("kind", "author")
    [ "Patrí to BVS.", "Doplnenie", "Interná správa" ].each { |text| assert_not_includes response.body, text }
  end

  test "activities leave out the author's name and email" do
    issue = issues(:one)
    Issues::UserComment.create!(
      text: "Ďakujem", user_author: users(:one), author_name: "Jozef Mokry", author_email: "jozef@example.org",
      ai_evaluation: {}, activity: issue.comment_activities.create!
    )
    Issues::ResponsibleSubjectComment.create!(
      text: "Opravíme.", responsible_subject_author: responsible_subjects(:two), activity: issue.comment_activities.create!
    )

    get api_v1_opsi_issue_url(issue), headers: auth

    assert_not_includes response.body, "Jozef"
    assert_not_includes response.body, "jozef@example.org"
    assert_not_includes response.body, users(:one).email
    assert_not_includes response.body, responsible_subjects(:two).subject_name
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
