require "test_helper"

class Triage::ArchivedIssuesImportTest < ActiveJob::TestCase
  # Triage as responsible_subjects:pre_activate leaves it: the group without an email address, one active 700 trigger
  FakeTriage = Struct.new(:groups, :triggers) do
    def find_group_by_name(name) = groups.find { _1.name == name }
    def get_triggers = triggers
  end

  setup do
    @municipality = municipalities(:Rajec)
    @municipality.update!(active: false)
    @to_import = issues(:without_triage_external_id)
    @to_import.update!(municipality: @municipality, state: issues_states(:archived), archived_state: issues_states(:resolved),
      created_at: Time.zone.local(2021, 5, 1))
    @too_old = issues(:legacy1)
    @too_old.update_columns(municipality_id: @municipality.id, created_at: Time.zone.local(2019, 5, 1), triage_external_id: nil, resolution_external_id: nil)
    @group = OpenStruct.new(id: 8, name: "Rajec", email_address_id: nil)
    @trigger = trigger(70, owner_id: 6)
  end

  test "enqueues the import of the issues created since 2020 that are not in Triage, owned by the agent of the 700 trigger" do
    import = build_import

    assert_enqueued_with(job: SyncIssueToTriageJob, args: [ @to_import, { import: true, owner_id: 6 } ], priority: 100) { import.run! }
    assert_enqueued_jobs 1, only: SyncIssueToTriageJob
  end

  test "imports the oldest issues first, with a limit the oldest of each original state, another run the rest" do
    older_resolved, rejected = issues(:one), issues(:two)
    [ [ older_resolved, :resolved, 2020 ], [ rejected, :rejected, 2022 ] ].each do |issue, state, year|
      issue.update_columns(municipality_id: @municipality.id, state_id: issues_states(:archived).id, archived_state_id: issues_states(state).id,
        created_at: Time.zone.local(year, 3, 1), triage_external_id: nil, resolution_external_id: nil)
    end
    import = build_import

    assert_equal [ older_resolved, @to_import, rejected ], import.issues_to_import
    assert_equal [ older_resolved, rejected ], import.issues_to_import(limit: 2)
    import.run!(limit: 2)
    assert_enqueued_jobs 2, only: SyncIssueToTriageJob
  end

  test "refuses an active municipality and one that was not pre-activated" do
    @municipality.update!(active: true)

    errors = build_import(groups: []).errors

    assert_includes errors, "Rajec (#{@municipality.id}) is active, its issues go to Triage as usual"
    assert_includes errors, "Triage has no group Rajec, run responsible_subjects:pre_activate MUNICIPALITY_ID=#{@municipality.id} first"
    assert_raises(Triage::ArchivedIssuesImport::Invalid) { build_import(groups: []).run! }
    assert_no_enqueued_jobs only: SyncIssueToTriageJob
  end

  test "refuses a group that sends emails" do
    @group.email_address_id = 3

    assert_match "Triage group Rajec sends emails from email address id 3, run responsible_subjects:pre_activate", build_import.errors.join
  end

  test "refuses a municipality without one active 700 trigger, its tickets have one owner" do
    assert_match "no active 700 trigger for Rajec", build_import(triggers: [ trigger(70, owner_id: 6, active: false) ]).errors.join
    assert_match "2 active 700 triggers for Rajec", build_import(triggers: [ @trigger, trigger(71, owner_id: 7) ]).errors.join
    assert_match "sets no owner", build_import(triggers: [ trigger(70, owner_id: nil) ]).errors.join
  end

  private

  def build_import(groups: [ @group ], triggers: [ @trigger ])
    Triage::ArchivedIssuesImport.new(municipality: @municipality, client: FakeTriage.new(groups, triggers))
  end

  def trigger(id, owner_id:, active: true)
    {
      "id" => id, "name" => "700 - Priradenie podnetu skupine Rajec Agent #{id}", "active" => active,
      "condition" => { "operator" => "OR", "conditions" => [
        { "operator" => "AND", "conditions" => [ { "name" => "ticket.address_municipality", "operator" => "is", "value" => [ "Rajec" ] } ] }
      ] },
      "perform" => { "ticket.owner_id" => ({ "pre_condition" => "specific", "value" => owner_id } if owner_id) }.compact
    }
  end
end
