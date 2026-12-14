require "test_helper"

class SyncIssueToTriageJobTest < ActiveJob::TestCase
  test "creates issue in triage zammad and sets its external ID if not yet created if import mode" do
    issue = issues(:without_triage_external_id)

    triage_zammad_client_mock = Minitest::Mock.new
    triage_zammad_client_mock.expect :get_groups, [
      OpenStruct.new(name: "Dobrovoľníci::Nitra"),
      OpenStruct.new(name: "Dobrovoľníci::Trenčín"),
      OpenStruct.new(name: "Dobrovoľníci::Prešov")
    ]
    triage_zammad_client_mock.expect :create_ticket_from_issue!, 99, [ issue ],
      **{
        issue_number: "T-#{issue.id}",
        process_type: "portal_issue_triage",
        state: "new",
        group: "Dobrovoľníci::Trenčín",
        owner_id: nil
      }

    ZammadApiClient.stub :new, triage_zammad_client_mock do
      SyncIssueToTriageJob.perform_now(issue, client: triage_zammad_client_mock, import: true)
    end

    assert_equal 99, issue.reload.triage_external_id
  end

  test "import of an issue in resolution starts its resolution when it was created, not now" do
    issue = issues(:without_triage_external_id)
    issue.update_columns(state_id: issues_states(:resolved).id, created_at: 3.years.ago.round, resolution_started_at: nil)

    triage_zammad_client_mock = Minitest::Mock.new
    triage_zammad_client_mock.expect :get_groups, [ OpenStruct.new(name: "Dobrovoľníci::Trenčín") ]
    triage_zammad_client_mock.expect :create_ticket_from_issue!, 99, [ issue ],
      issue_number: "R-#{issue.id}", process_type: "portal_issue_resolution", state: "closed", group: "Dobrovoľníci::Trenčín", owner_id: nil

    SyncIssueToTriageJob.perform_now(issue, client: triage_zammad_client_mock, import: true, sync_activities: false)

    issue.reload
    assert_equal 99, issue.resolution_external_id
    assert_equal issue.created_at, issue.resolution_started_at
    assert_equal issue.created_at, issue.effective_at
  end

  test "creates issue in triage zammad and sets its external ID if not yet created" do
    issue = issues(:without_triage_external_id)

    triage_zammad_client_mock = Minitest::Mock.new
    triage_zammad_client_mock.expect :get_groups, [
      OpenStruct.new(name: "Dobrovoľníci::Nitra"),
      OpenStruct.new(name: "Dobrovoľníci::Trenčín"),
      OpenStruct.new(name: "Dobrovoľníci::Prešov")
    ]
    triage_zammad_client_mock.expect :create_ticket_from_issue!, 99, [ issue ],
    **{
      issue_number: "T-#{issue.id}"
    }

    ZammadApiClient.stub :new, triage_zammad_client_mock do
      SyncIssueToTriageJob.perform_now(issue, client: triage_zammad_client_mock)
    end

    assert_equal 99, issue.reload.triage_external_id
  end

  test "creates issue with its author in triage zammad and sets external IDs if not yet created if import mode" do
    issue = issues(:without_triage_external_id)
    issue.update!(author: users(:two))

    triage_zammad_client_mock = Minitest::Mock.new
    triage_zammad_client_mock.expect :get_groups, [
      OpenStruct.new(name: "Dobrovoľníci::Nitra"),
      OpenStruct.new(name: "Dobrovoľníci::Trenčín"),
      OpenStruct.new(name: "Dobrovoľníci::Prešov")
    ]
    triage_zammad_client_mock.expect :create_customer!, 9, [ issue.author ]
    triage_zammad_client_mock.expect :create_ticket_from_issue!, 99, [ issue ],
      **{
        issue_number: "T-#{issue.id}",
        process_type: "portal_issue_triage",
        state: "new",
        group: "Dobrovoľníci::Trenčín",
        owner_id: nil
      }

    ZammadApiClient.stub :new, triage_zammad_client_mock do
      SyncIssueToTriageJob.perform_now(issue, client: triage_zammad_client_mock, import: true)
    end

    assert_equal 9, issue.author.reload.external_id
    assert_equal 99, issue.reload.triage_external_id
  end

  test "creates issue with its author in triage zammad and sets external IDs if not yet created" do
    issue = issues(:without_triage_external_id)
    issue.update!(author: users(:two))

    triage_zammad_client_mock = Minitest::Mock.new
    triage_zammad_client_mock.expect :get_groups, [
      OpenStruct.new(name: "Dobrovoľníci::Nitra"),
      OpenStruct.new(name: "Dobrovoľníci::Trenčín"),
      OpenStruct.new(name: "Dobrovoľníci::Prešov")
    ]
    triage_zammad_client_mock.expect :create_customer!, 9, [ issue.author ]
    triage_zammad_client_mock.expect :create_ticket_from_issue!, 99, [ issue ],
    **{
      issue_number: "T-#{issue.id}"
    }

    ZammadApiClient.stub :new, triage_zammad_client_mock do
      SyncIssueToTriageJob.perform_now(issue, client: triage_zammad_client_mock)
    end

    assert_equal 9, issue.author.reload.external_id
    assert_equal 99, issue.reload.triage_external_id
  end

  test "import gives the ticket the owner of the municipality's 700 trigger, not the issue's agent of the old portal" do
    issue = issues(:without_triage_external_id)
    issue.update!(owner: legacy_agents(:two))

    triage_zammad_client_mock = Minitest::Mock.new
    triage_zammad_client_mock.expect :get_groups, [ OpenStruct.new(name: "Dobrovoľníci::Trenčín") ]
    triage_zammad_client_mock.expect :create_ticket_from_issue!, 99, [ issue ],
      issue_number: "T-#{issue.id}", process_type: "portal_issue_triage", state: "new", group: "Dobrovoľníci::Trenčín", owner_id: 6

    SyncIssueToTriageJob.perform_now(issue, client: triage_zammad_client_mock, import: true, owner_id: 6, sync_activities: false)

    assert_mock triage_zammad_client_mock
    assert_nil issue.owner.reload.external_id
    assert_equal 99, issue.reload.triage_external_id
  end

  test "import leaves the issue archived when its ticket fails, its retry imports it" do
    issue = issues(:without_triage_external_id)
    issue.update!(municipality: municipalities(:Rajec), state: issues_states(:archived), archived_state: issues_states(:resolved))
    failing = Object.new
    def failing.get_groups = [ OpenStruct.new(name: "Rajec") ]
    def failing.create_ticket_from_issue!(*) = raise(Faraday::ConnectionFailed, "Triage is down")

    assert_raises(Faraday::ConnectionFailed) do
      SyncIssueToTriageJob.new.perform(issue, client: failing, import: true, sync_activities: false)
    end

    assert_equal "archived", issue.reload.state.key
    assert_nil issue.resolution_external_id
    assert_includes Triage::ArchivedIssuesImport.new(municipality: issue.municipality, client: nil).issues, issue
  end

  test "updates existing issue in resolution process attributes" do
    issue = issues(:one)
    issue_last_synced_at = issue.last_synced_at

    triage_zammad_client_mock = Minitest::Mock.new
    triage_zammad_client_mock.expect :get_groups, [
      OpenStruct.new(name: "Dobrovoľníci::Nitra"),
      OpenStruct.new(name: "Dobrovoľníci::Trenčín"),
      OpenStruct.new(name: "Dobrovoľníci::Prešov"),
      OpenStruct.new(name: "Dobrovoľníci::Bratislava")
    ]
    triage_zammad_client_mock.expect :update_ticket_from_issue!, nil, [ issue.resolution_external_id, issue ]

    ZammadApiClient.stub :new, triage_zammad_client_mock do
      SyncIssueToTriageJob.perform_now(issue, client: triage_zammad_client_mock)
    end

    assert_not_equal issue_last_synced_at, issue.last_synced_at
  end

  test "import takes an archived issue of an archived municipality out of the archive without notifying its subscribers" do
    issue = issues(:without_triage_external_id)
    issue.update!(municipality: municipalities(:Rajec), state: issues_states(:archived), archived_state: issues_states(:resolved))
    IssueSubscription.create!(issue: issue, subscriber: issue.author)

    client = Minitest::Mock.new
    client.expect :get_groups, [ OpenStruct.new(name: "Rajec") ]
    client.expect :create_ticket_from_issue!, 99, [ issue ],
      issue_number: "R-#{issue.id.to_s.rjust(4, "0")}", process_type: "portal_issue_resolution", state: "closed", group: "Rajec", owner_id: nil

    assert_no_enqueued_jobs only: [ Notifications::PublishIssueAcceptedJob, Notifications::PublishIssueStateChangedJob ] do
      SyncIssueToTriageJob.perform_now(issue, client: client, import: true, sync_activities: false)
    end

    client.verify
    issue.reload
    assert_equal "resolved", issue.state.key
    assert_equal 99, issue.resolution_external_id
    assert issue.archived?, "hidden on the portal while its municipality is archived"
  end

  test "an issue of an archived municipality is not sent to Triage without import" do
    issue = issues(:without_triage_external_id)
    issue.update!(municipality: municipalities(:Rajec))

    SyncIssueToTriageJob.perform_now(issue, client: Minitest::Mock.new)

    assert_nil issue.reload.triage_external_id
  end

  test "import sends its requests with the import client" do
    issue = issues(:without_triage_external_id)
    import_client = Minitest::Mock.new
    import_client.expect :get_groups, [ OpenStruct.new(name: "Dobrovoľníci::Trenčín") ]
    import_client.expect :create_ticket_from_issue!, 99, [ issue ], issue_number: String, process_type: String, state: String, group: String, owner_id: nil

    TriageZammadEnvironment.stub :import_client, import_client do
      SyncIssueToTriageJob.perform_now(issue, import: true, sync_activities: false)
    end

    import_client.verify
    assert_equal 99, issue.reload.triage_external_id
  end

  test "import puts the issue of a city part into its group, otherwise into the municipality's" do
    issue = issues(:without_triage_external_id)
    issue.update!(municipality_id: 1, municipality_district: municipality_districts(:Ružinov))

    [ [ [ "Bratislava::Ružinov", "Bratislava" ], "Bratislava::Ružinov" ], [ [ "Bratislava::Staré Mesto", "Bratislava" ], "Bratislava" ] ].each do |groups, expected|
      client = Minitest::Mock.new
      client.expect :get_groups, groups.map { OpenStruct.new(name: _1) }
      client.expect :create_ticket_from_issue!, 99, [ issue ], issue_number: String, process_type: String, state: String, group: expected, owner_id: nil

      SyncIssueToTriageJob.perform_now(issue, client: client, import: true, sync_activities: false)

      client.verify
      assert_equal 99, issue.reload.triage_external_id
      issue.update_columns(triage_external_id: nil)
    end
  end
end
