require "test_helper"
require "test_helpers/zammad_helper"
require "test_helpers/checklist_helper"

class ResponsibleSubjects::PreActivationTest < ActiveSupport::TestCase
  include ZammadHelper
  include ChecklistHelper

  setup do
    @client = ZammadApiClient.new(url: ENV.fetch("TRIAGE_ZAMMAD_URL"), http_token: "token")
    @municipality = Municipality.create!(name: "Nižná", district: districts(:za_kraj), latitude: 48.5, longitude: 17.5,
      active: false, archived: true)
    stub_zammad(:get, "users/3", fixture: "zammad/user_agent")
    stub_zammad(:get, "email_addresses", body: [ { id: 1, email: "podnety@triaz.odkazprestarostu.sk" } ])
    stub_zammad(:get, "roles", body: [ { id: 8, name: "Portal Tech Account", group_ids: { "1" => [ "full" ] } } ])
    stub_zammad(:get, "groups", body: [ { id: 1, name: "Incoming" } ])
    stub_zammad(:get, "triggers", body: [])
    stub_zammad(:get, "users/search", body: [ zammad_fixture("zammad/user_agent") ]).with(query: hash_including("query" => "agent@example.org"))
    stub_zammad(:post, "users", status: 201, body: { id: 58 })
    stub_zammad(:post, "groups", status: 201, body: { id: 9, name: "Nižná" })
    stub_zammad(:put, "roles/8", body: { id: 8 })
    stub_zammad(:put, "users/3", fixture: "zammad/user_agent")
    stub_zammad(:post, "triggers", status: 201, body: { id: 70 })
  end

  test "call creates the group without an email address and the 700 trigger of the agent, it activates nothing" do
    pre_activation = build_pre_activation
    assert_entry pre_activation, "group", nil, :new, "create", changes: [
      "name Nižná", "email address none", "access of role Portal Tech Account full"
    ]
    assert_entry pre_activation, "municipality", "Nižná", :fix, "reuse", changes: []

    responsible_subject = pre_activation.call

    assert_not_predicate responsible_subject, :active?
    assert_equal "58", responsible_subject.external_id
    assert_not_predicate @municipality.reload, :active?
    assert_predicate @municipality, :archived?
    assert_requested :post, zammad_url("groups"), query: hash_including({}), body: hash_including("name" => "Nižná", "email_address_id" => nil)
    assert_requested :put, zammad_url("users/3"), query: hash_including({}), body: { "groups" => { "Incoming" => "full", "Nižná" => "full" } }
    assert_requested :post, zammad_url("triggers"), body: hash_including(
      "active" => true,
      "perform" => hash_including("ticket.group_id" => { "value" => 9 }, "ticket.owner_id" => { "pre_condition" => "specific", "value" => 3 })
    )
  end

  test "call takes the email address off an existing group and reuses the existing responsible subject" do
    existing = ResponsibleSubject.create!(subject_name: "Nižná", municipality: @municipality,
      responsible_subjects_type: responsible_subjects_types(:city), pro: false, active: false)
    stub_zammad(:get, "groups", body: [ { id: 1, name: "Incoming" }, { id: 9, name: "Nižná", active: true, email_address_id: 1,
      follow_up_possible: "yes", follow_up_assignment: true } ])
    stub_zammad(:put, "groups/9", body: { id: 9 })

    pre_activation = build_pre_activation
    assert_entry pre_activation, "group", "Nižná (9)", :ok, "reuse", changes: [
      "email address id 1 → none", "access of role Portal Tech Account none → full"
    ]

    assert_no_difference -> { ResponsibleSubject.count } do
      assert_equal existing, pre_activation.call
    end
    assert_requested :put, zammad_url("groups/9"), body: { "email_address_id" => nil }
  end

  test "validate! rejects an active municipality" do
    @municipality.update!(active: true, archived: false)

    error = assert_raises(ResponsibleSubjects::PreActivation::Invalid) { build_pre_activation.validate! }

    assert_includes error.message, "Municipality Nižná (#{@municipality.id}) is already active"
  end

  private

  def build_pre_activation
    ResponsibleSubjects::PreActivation.new(municipality_id: @municipality.id, triage_agent_email: "agent@example.org", client: @client)
  end
end
