require "test_helper"

class Connector::SyncBackofficeArticleVisibilityFromTriageJobTest < ActiveJob::TestCase
  HIDDEN_NOTE = "Agent Odkazu pre starostu skryl komentár z 12. 11. 2026 14:03: „Odpoveď zodpovedného subjektu.“. Na portáli sa nezobrazuje a nie je možné ho zverejniť."
  SHOWN_NOTE = "Agent Odkazu pre starostu znova zverejnil komentár z 12. 11. 2026 14:03: „Odpoveď zodpovedného subjektu.“."

  def setup
    @tenant = connector_tenants(:default)
    @tenant.activities.create!(triage_external_id: 17, backoffice_external_id: 9)
  end

  def backoffice_article(internal:, hidden_by_agent: false)
    {
      "id" => 9,
      "ticket_id" => 500,
      "created_at" => "2026-11-12T13:03:00.000Z",
      "body" => "<p>Odpoveď zodpovedného subjektu.</p>",
      "internal" => internal,
      "preferences" => hidden_by_agent ? { "ops_hidden_by_agent" => true } : {}
    }
  end

  def backoffice_client(article)
    client = Minitest::Mock.new
    client.expect :find_article, article, [ 9 ]
    client
  end

  def perform(hidden, client, activity_id: 17)
    Connector::SyncBackofficeArticleVisibilityFromTriageJob.perform_now(@tenant, activity_id, hidden, zammad_api_client: client)
  end

  test "hides a public article, flags it and adds a note" do
    client = backoffice_client(backoffice_article(internal: false))
    client.expect :update_article_visibility!, nil, [ 9 ], internal: true, hidden_by_agent: true
    client.expect :create_internal_note!, nil, [ 500, HIDDEN_NOTE ]

    perform(true, client)

    assert_mock client
  end

  test "leaves an article the subject already hid" do
    client = backoffice_client(backoffice_article(internal: true))

    perform(true, client)

    assert_mock client
  end

  test "publishes an agent-hidden article again" do
    client = backoffice_client(backoffice_article(internal: true, hidden_by_agent: true))
    client.expect :update_article_visibility!, nil, [ 9 ], internal: false, hidden_by_agent: false
    client.expect :create_internal_note!, nil, [ 500, SHOWN_NOTE ]

    perform(false, client)

    assert_mock client
  end

  test "only clears the flag when support already published the article" do
    client = backoffice_client(backoffice_article(internal: false, hidden_by_agent: true))
    client.expect :update_article_visibility!, nil, [ 9 ], internal: false, hidden_by_agent: false

    perform(false, client)

    assert_mock client
  end

  test "keeps a subject-hidden article hidden when an agent shows it in triage" do
    client = backoffice_client(backoffice_article(internal: true))

    perform(false, client)

    assert_mock client
  end

  test "ignores a stale event the portal has already moved past" do
    Issues::ResponsibleSubjectComment.create!(
      text: "Odpoveď zodpovedného subjektu.",
      responsible_subject_author: responsible_subjects(:one),
      triage_external_id: 17,
      hidden: false,
      activity: Issues::CommentActivity.new(issue: issues(:two))
    )
    client = Minitest::Mock.new

    perform(true, client)

    assert_mock client
  end

  test "does nothing without an activity mapping" do
    client = Minitest::Mock.new

    perform(true, client, activity_id: 99)

    assert_mock client
  end
end
