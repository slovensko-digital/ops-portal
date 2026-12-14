require "test_helper"

class Triage::ArchivedIssuesImportTest < ActiveJob::TestCase
  setup do
    @municipality = municipalities(:Rajec)
    @municipality.update!(active: false)
    @to_import = issues(:without_triage_external_id)
    @to_import.update!(municipality: @municipality, state: issues_states(:archived), archived_state: issues_states(:resolved),
      created_at: Time.zone.local(2021, 5, 1))
    @too_old = issues(:legacy1)
    @too_old.update_columns(municipality_id: @municipality.id, created_at: Time.zone.local(2019, 5, 1), triage_external_id: nil, resolution_external_id: nil)
  end

  test "enqueues the import of the issues created since 2020 that are not in Triage" do
    client = Minitest::Mock.new
    client.expect :find_group_by_name, OpenStruct.new(id: 8, name: "Rajec"), [ "Rajec" ]

    import = Triage::ArchivedIssuesImport.new(municipality: @municipality, client: client)

    assert_enqueued_with(job: SyncIssueToTriageJob, args: [ @to_import, { import: true } ], priority: 100) { import.run! }
    assert_enqueued_jobs 1, only: SyncIssueToTriageJob
  end

  test "creates the municipality's group with the admin client when Triage has none" do
    client = Minitest::Mock.new
    client.expect :find_group_by_name, nil, [ "Rajec" ]
    client.expect :find_group_by_name, OpenStruct.new(id: 8, name: "Rajec"), [ "Rajec" ]
    setup_client = Minitest::Mock.new
    setup_client.expect :nil?, false
    setup_client.expect :find_email_address, { "id" => 3 }, [ ResponsibleSubjects::TriageSetup::GROUP_EMAIL_ADDRESS ]
    setup_client.expect :create_group!, 8, [ "Rajec" ], email_address_id: 3
    setup_client.expect :add_group_to_role!, nil, [ "Portal Tech Account", 8 ]

    Triage::ArchivedIssuesImport.new(municipality: @municipality, client: client, setup_client: setup_client).run!

    assert_mock client
    assert_mock setup_client
  end

  test "refuses an active municipality and a missing group without the admin client" do
    @municipality.update!(active: true)
    client = Minitest::Mock.new
    client.expect :find_group_by_name, nil, [ "Rajec" ]

    error = assert_raises(Triage::ArchivedIssuesImport::Invalid) do
      Triage::ArchivedIssuesImport.new(municipality: @municipality, client: client).run!
    end

    assert_match "is active", error.message
    assert_match "TRIAGE_ZAMMAD_ADMIN_API_TOKEN", error.message
    assert_no_enqueued_jobs only: SyncIssueToTriageJob
  end
end
