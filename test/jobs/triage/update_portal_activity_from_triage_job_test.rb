require "test_helper"
require "test_helpers/triage_helper"

class Triage::UpdatePortalActivityFromTriageJobTest < ActiveJob::TestCase
  include TriageHelper

  setup do
    @comment = issues_comments(:two_comment1)
    @comment.update_columns(triage_external_id: 7, text: "Komentár")
  end

  test "hides the comment when the article became internal" do
    client = Minitest::Mock.new
    client.expect :find_article, [ Object.new, OpenStruct.new(internal: true) ], [ 3, "7" ]

    Triage::UpdatePortalActivityFromTriageJob.new.perform(3, "7", triage_zammad_client: client)

    assert_mock client
    assert @comment.reload.hidden
  end

  test "hiding the comment recalculates the issue counters" do
    issue = @comment.issue
    issue.update_columns(comments_count: 99)
    client = Minitest::Mock.new
    client.expect :find_article, [ Object.new, OpenStruct.new(internal: true) ], [ 3, "7" ]

    Triage::UpdatePortalActivityFromTriageJob.new.perform(3, "7", triage_zammad_client: client)

    assert_mock client
    assert_equal issue.reload.visible_activity_objects.count, issue.comments_count
  end

  test "shows the comment again when the article became public" do
    @comment.update_columns(hidden: true)
    client = Minitest::Mock.new
    client.expect :find_article, [ Object.new, OpenStruct.new(internal: false) ], [ 3, "7" ]

    Triage::UpdatePortalActivityFromTriageJob.new.perform(3, "7", triage_zammad_client: client)

    assert_not @comment.reload.hidden
  end

  test "missing article leaves the comment alone" do
    client = Minitest::Mock.new
    client.expect :find_article, nil, [ 3, "7" ]

    Triage::UpdatePortalActivityFromTriageJob.new.perform(3, "7", triage_zammad_client: client)

    assert_not @comment.reload.hidden
  end

  test "unknown article is imported as a new activity" do
    client = Minitest::Mock.new
    client.expect :get_ticket, triage_ticket(issues(:two)), [ 3 ]
    client.expect :get_article, triage_article(article_type: :agent_portal_comment, body: "Nový článok"), [ 3, "8" ], allowed_article_types: Array

    assert_difference -> { issues(:two).comments.count }, 1 do
      Triage::UpdatePortalActivityFromTriageJob.new.perform(3, "8", triage_zammad_client: client)
    end

    assert_mock client
  end

  test "a failing import of an unknown article fails with its own error" do
    # a plain object like ZammadApiClient, which ActiveJob can't serialize
    client = Object.new
    def client.get_ticket(_ticket_id) = nil

    error = assert_raises(RuntimeError) do
      Triage::UpdatePortalActivityFromTriageJob.new.perform(3, "8", triage_zammad_client: client)
    end

    assert_equal "Ticket not found", error.message
    assert_no_enqueued_jobs
  end

  test "hiding the only visible responsible subject comment reverts the issue state" do
    responsible_subject_comment
    client = triage_client(internal: true, ops_state: "in_progress")
    client.expect :update_ticket!, nil, [ 3, { "ops_state" => "sent_to_responsible" } ]

    Triage::UpdatePortalActivityFromTriageJob.new.perform(3, "17", triage_zammad_client: client)

    assert_mock client
  end

  test "hiding keeps the state when another visible responsible subject comment remains" do
    responsible_subject_comment
    responsible_subject_comment(triage_external_id: 18)
    client = triage_client(internal: true, ops_state: "in_progress")

    Triage::UpdatePortalActivityFromTriageJob.new.perform(3, "17", triage_zammad_client: client)

    assert_mock client
  end

  test "hiding does not override a state the agent already changed" do
    responsible_subject_comment
    client = triage_client(internal: true, ops_state: "closed")

    Triage::UpdatePortalActivityFromTriageJob.new.perform(3, "17", triage_zammad_client: client)

    assert_mock client
  end

  test "showing a responsible subject comment advances sent_to_responsible to in_progress" do
    responsible_subject_comment(hidden: true)
    client = triage_client(internal: false, ops_state: "sent_to_responsible")
    client.expect :update_ticket!, nil, [ 3, { "ops_state" => "in_progress" } ]

    Triage::UpdatePortalActivityFromTriageJob.new.perform(3, "17", triage_zammad_client: client)

    assert_mock client
  end

  test "showing leaves an unresolved issue alone" do
    responsible_subject_comment(hidden: true)
    client = triage_client(internal: false, ops_state: "unresolved")

    Triage::UpdatePortalActivityFromTriageJob.new.perform(3, "17", triage_zammad_client: client)

    assert_mock client
  end

  test "hiding a pro subject's comment notifies its clients" do
    issues(:two).update!(responsible_subject: responsible_subjects(:pro))
    responsible_subject_comment
    client = triage_client(internal: true, ops_state: "closed")
    client.expect :current_user_id, PORTAL_API_USER_ID

    Triage::UpdatePortalActivityFromTriageJob.new.perform(3, "17", triage_zammad_client: client)

    assert_mock client
    _client, _webhook_id, payload = last_enqueued_arguments(Triage::FireWebhookJob)
    assert_equal "activity.visibility_changed", payload[:type]
    assert_equal({ subject_id: clients(:pro_backoffice).id, issue_id: 2, activity_id: 17, hidden: true }, payload[:data])
  end

  test "showing a pro subject's comment notifies its clients with hidden false" do
    issues(:two).update!(responsible_subject: responsible_subjects(:pro))
    responsible_subject_comment(hidden: true)
    client = triage_client(internal: false, ops_state: "closed")
    client.expect :current_user_id, PORTAL_API_USER_ID

    Triage::UpdatePortalActivityFromTriageJob.new.perform(3, "17", triage_zammad_client: client)

    assert_mock client
    _client, _webhook_id, payload = last_enqueued_arguments(Triage::FireWebhookJob)
    assert_equal({ subject_id: clients(:pro_backoffice).id, issue_id: 2, activity_id: 17, hidden: false }, payload[:data])
  end

  test "a non pro subject's comment fires no webhook" do
    issues(:two).update!(responsible_subject: responsible_subjects(:one))
    responsible_subject_comment
    client = triage_client(internal: true, ops_state: "closed")

    assert_no_enqueued_jobs(only: Triage::FireWebhookJob) do
      Triage::UpdatePortalActivityFromTriageJob.new.perform(3, "17", triage_zammad_client: client)
    end
  end

  test "a visibility change the portal made itself fires no webhook" do
    issues(:two).update!(responsible_subject: responsible_subjects(:pro))
    responsible_subject_comment
    client = triage_client(internal: true, ops_state: "closed", updated_by_id: PORTAL_API_USER_ID)
    client.expect :current_user_id, PORTAL_API_USER_ID

    assert_no_enqueued_jobs(only: Triage::FireWebhookJob) do
      Triage::UpdatePortalActivityFromTriageJob.new.perform(3, "17", triage_zammad_client: client)
    end
    assert_mock client
  end

  test "a failed state update is applied when the job runs again" do
    comment = responsible_subject_comment
    failing_client = Minitest::Mock.new
    failing_client.expect :find_article, [ Object.new, OpenStruct.new(internal: true, updated_by_id: AGENT_ID) ], [ 3, "17" ]
    failing_client.expect(:ticket_ops_state, nil) { |_ticket_id| raise Faraday::TimeoutError }

    assert_raises(Faraday::TimeoutError) do
      Triage::UpdatePortalActivityFromTriageJob.new.perform(3, "17", triage_zammad_client: failing_client)
    end
    assert_not comment.reload.hidden

    client = triage_client(internal: true, ops_state: "in_progress")
    client.expect :update_ticket!, nil, [ 3, { "ops_state" => "sent_to_responsible" } ]

    Triage::UpdatePortalActivityFromTriageJob.new.perform(3, "17", triage_zammad_client: client)

    assert_mock client
    assert comment.reload.hidden
  end

  private

  AGENT_ID = 3
  PORTAL_API_USER_ID = 5

  def responsible_subject_comment(triage_external_id: 17, hidden: false)
    Issues::ResponsibleSubjectComment.create!(
      text: "Odpoveď zodpovedného subjektu.",
      responsible_subject_author: responsible_subjects(:one),
      triage_external_id: triage_external_id,
      hidden: hidden,
      activity: Issues::CommentActivity.new(issue: issues(:two))
    )
  end

  # issue two resolves in triage ticket 3
  def triage_client(internal:, ops_state:, updated_by_id: AGENT_ID)
    client = Minitest::Mock.new
    client.expect :find_article, [ Object.new, OpenStruct.new(internal: internal, updated_by_id: updated_by_id) ], [ 3, "17" ]
    client.expect :ticket_ops_state, ops_state, [ 3 ]
    client
  end
end
