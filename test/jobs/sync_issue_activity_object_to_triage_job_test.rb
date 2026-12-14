require "test_helper"

class SyncIssueActivityObjectToTriageJobTest < ActiveJob::TestCase
  setup do
    @issue = issues(:one)

    activity = Issues::UpdateActivity.create!(issue: @issue)

    @issue_update = Issues::Update.new(
      activity: activity,
      author: @issue.author,
      text: "Vyriešené!",
      resolves_issue: true,
      published: true
    )

    @issue_update.attachments.attach(
      io: File.open(Rails.root.join("test/fixtures/files/graffiti-with-geo.jpg")),
      filename: "graffiti-with-geo.jpg",
      content_type: "image/jpeg"
    )

    @issue_update.save!
  end

  test "creates verification ticket and auto-resolves issue in triage when author marks it resolved" do
    triage_zammad_client_mock = Minitest::Mock.new

    triage_zammad_client_mock.expect :create_ticket_from_issue_update!, 99, [ @issue_update ]

    # the verification ticket is closed with the same client
    triage_zammad_client_mock.expect :close_ticket!, nil, [ "99" ]
    triage_zammad_client_mock.expect :create_system_note!, nil, [ "99", "Overenie podnetu bolo prijaté." ]

    triage_zammad_client_mock.expect :create_system_note!, nil, [
      @issue.resolution_external_id,
      "Stav podnetu bol zmenený na Vyriešený na základe informácie od zadávateľa podnetu."
    ], **{
      internal: false,
      sender: "Agent"
    }

    triage_zammad_client_mock.expect :update_ticket!, nil, [
      @issue.resolution_external_id,
      { "ops_state" => "resolved", "state" => "closed" }
    ]
    triage_zammad_client_mock.expect :create_article!, 7, [ @issue.resolution_external_id, @issue_update ], sender: "Customer"

    SyncIssueActivityObjectToTriageJob.new.perform(
      issue: @issue,
      activity_object: @issue_update,
      client: triage_zammad_client_mock
    )

    assert_equal "99", @issue_update.reload.external_id
    assert @issue_update.approved?
    assert @issue_update.confirmed?
    assert_equal 7, @issue_update.triage_external_id
    assert_mock triage_zammad_client_mock
  end

  test "creates verification ticket but does not auto-resolve issue if author is different" do
    @issue_update.update!(author_id: users(:two).id)

    triage_zammad_client_mock = Minitest::Mock.new
    triage_zammad_client_mock.expect :create_ticket_from_issue_update!, 99, [ @issue_update ]

    SyncIssueActivityObjectToTriageJob.new.perform(
      issue: @issue,
      activity_object: @issue_update,
      client: triage_zammad_client_mock
    )

    assert_equal "99", @issue_update.reload.external_id
    assert_mock triage_zammad_client_mock
  end

  test "creates verification ticket but does not auto-resolve issue if resolves_issue is false" do
    @issue_update.update!(resolves_issue: false)

    triage_zammad_client_mock = Minitest::Mock.new
    triage_zammad_client_mock.expect :create_ticket_from_issue_update!, 99, [ @issue_update ]

    SyncIssueActivityObjectToTriageJob.new.perform(
      issue: @issue,
      activity_object: @issue_update,
      client: triage_zammad_client_mock
    )

    assert_equal "99", @issue_update.reload.external_id
    assert_mock triage_zammad_client_mock
  end

  test "import creates the verification ticket of an update published in the old portal, then adds it to the resolution ticket" do
    @issue_update.update!(legacy_id: 123)

    # create_ticket_from_issue_update! creates it accepted, the issue's state stays as imported
    triage_zammad_client_mock = Minitest::Mock.new
    triage_zammad_client_mock.expect :create_ticket_from_issue_update!, 99, [ @issue_update ]
    triage_zammad_client_mock.expect :check_import_mode!, nil
    triage_zammad_client_mock.expect :create_article!, 77, [ @issue.resolution_external_id, @issue_update ], sender: "Customer"

    SyncIssueActivityObjectToTriageJob.new.perform(issue: @issue, activity_object: @issue_update, client: triage_zammad_client_mock, import: true)

    assert_mock triage_zammad_client_mock
    assert_equal "99", @issue_update.reload.external_id
    assert_equal 77, @issue_update.triage_external_id
  end

  test "import adds an update published in the old portal without an author to the resolution ticket, without a verification ticket" do
    @issue_update.update!(legacy_id: 123, resolves_issue: false, author: nil)

    triage_zammad_client_mock = Minitest::Mock.new
    triage_zammad_client_mock.expect :check_import_mode!, nil
    triage_zammad_client_mock.expect :create_article!, 77, [ @issue.resolution_external_id, @issue_update ], sender: "Customer"

    SyncIssueActivityObjectToTriageJob.new.perform(issue: @issue, activity_object: @issue_update, client: triage_zammad_client_mock, import: true)

    assert_mock triage_zammad_client_mock
    assert_equal 77, @issue_update.reload.triage_external_id
  end

  test "does nothing if issue update already has external_id" do
    @issue_update.update!(external_id: "99", confirmed: false)

    triage_zammad_client_mock = Minitest::Mock.new

    SyncIssueActivityObjectToTriageJob.new.perform(
      issue: @issue,
      activity_object: @issue_update,
      client: triage_zammad_client_mock
    )

    assert_equal "99", @issue_update.reload.external_id
    assert_mock triage_zammad_client_mock
  end
end
