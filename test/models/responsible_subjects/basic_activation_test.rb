require "test_helper"
require "test_helpers/zammad_helper"
require "test_helpers/checklist_helper"

class ResponsibleSubjects::BasicActivationTest < ActiveSupport::TestCase
  include ZammadHelper
  include ChecklistHelper

  setup do
    @client = ZammadApiClient.new(url: ENV.fetch("TRIAGE_ZAMMAD_URL"), http_token: "token")
    stub_triage
  end

  test "call creates the municipality, the responsible subject and their Triage setup, then activates them" do
    stub_creation

    responsible_subject = build_activation.call

    municipality = responsible_subject.municipality
    assert_equal "Nižná", municipality.name
    assert_equal districts(:za_kraj), municipality.district
    assert_predicate municipality, :active?
    assert_equal municipality, municipality_boundaries(:unmatched_municipality).reload.municipality
    assert MunicipalityBoundary.containing_point(municipality.latitude, municipality.longitude).exists?(municipality_boundaries(:unmatched_municipality).id)

    assert_equal "Nižná", responsible_subject.subject_name
    assert_equal "starosta@nizna.sk", responsible_subject.email
    assert_equal responsible_subjects_types(:city), responsible_subject.responsible_subjects_type
    assert_predicate responsible_subject, :active?
    assert_not responsible_subject.pro
    assert_equal "58", responsible_subject.external_id
    assert_requested :post, zammad_url("users"), query: hash_including({}), body: hash_including(
      "firstname" => "Nižná", "login" => "ops-rs-#{responsible_subject.id}", "roles" => [ "Zodpovedný Subjekt" ]
    )

    assert_requested :post, zammad_url("groups"), query: hash_including({}),
      body: hash_including("name" => "Nižná", "email_address_id" => 1)
    assert_requested :put, zammad_url("roles/8"), body: { "group_ids" => { "1" => [ "full" ], "9" => [ "full" ] } }
    assert_requested :post, zammad_url("organizations"), query: hash_including({}), body: hash_including("name" => "Nižná", "shared" => false)
    assert_requested :put, zammad_url("users/3"), query: hash_including({}),
      body: { "groups" => { "Incoming" => "full", "Nižná" => "full" } }
    assert_requested :post, zammad_url("triggers"), body: hash_including(
      "name" => "700 - Priradenie podnetu skupine Nižná Agent Smith",
      "condition" => {
        "operator" => "OR",
        "conditions" => [
          {
            "operator" => "AND",
            "conditions" => [
              { "name" => "ticket.action", "operator" => "is", "value" => "create" },
              { "name" => "ticket.process_type", "operator" => "is", "value" => [ "portal_issue_verification", "portal_issue_triage" ] },
              { "name" => "ticket.address_municipality", "operator" => "is", "value" => [ "Nižná" ] }
            ]
          },
          {
            "operator" => "AND",
            "conditions" => [
              { "name" => "ticket.responsible_subject", "operator" => "has changed", "value" => [] },
              { "name" => "ticket.responsible_subject", "operator" => "is", "value" => [ { "label" => "Nižná", "value" => responsible_subject.id } ] }
            ]
          }
        ]
      },
      "perform" => {
        "ticket.group_id" => { "value" => 9 },
        "ticket.owner_id" => { "pre_condition" => "specific", "value" => 3 },
        "ticket.responsible_subject" => { "value" => { "value" => responsible_subject.id, "label" => "Nižná" } }
      }
    )
    assert_requested :post, zammad_url("users"), query: hash_including({}), body: hash_including(
      "email" => "starosta@nizna.sk", "firstname" => "starosta", "lastname" => "Nižná", "organization" => "Nižná",
      "roles" => [ "Externý zodpovedný subjekt" ]
    )
    assert_requested :post, zammad_url("users"), query: hash_including({}), body: hash_including(
      "email" => "jan.novak@nizna.sk", "firstname" => "Jan", "lastname" => "Novak", "organization" => "Nižná", "roles" => [ "Customer" ]
    )
    assert_requested :post, zammad_url("users"), query: hash_including({}), body: hash_including(
      "email" => "podatelna@nizna.sk", "firstname" => "podatelna", "lastname" => "Nižná", "organization" => "Nižná",
      "roles" => [ "Customer" ]
    )

    users = User::ResponsibleSubject.where(responsible_subject: responsible_subject).order(:external_id)
    assert_equal [ [ 59, "starosta@nizna.sk" ], [ 60, "jan.novak@nizna.sk" ], [ 61, "podatelna@nizna.sk" ] ], users.pluck(:external_id, :email)
  end

  test "call fails with the Triage error when a user can't be read back" do
    stub_creation
    stub_zammad(:get, "users/59", status: 500, body: { error: "Internal Server Error" })

    assert_raises(RuntimeError) { build_activation.call }
  end

  test "validate! passes for a new municipality" do
    assert_nothing_raised { build_activation.validate! }
  end

  test "validate! rejects a boundary that is a district or already belongs to a municipality" do
    assert_invalid "only municipality boundaries are supported", boundary_id: municipality_boundaries(:stare_mesto).id
    assert_invalid "already belongs to municipality Trenčín", boundary_id: municipality_boundaries(:trencin).id
    assert_invalid "Municipality boundary \"0\" does not exist", boundary_id: "0"
  end

  test "validate! rejects an active municipality and a responsible subject of a new municipality that already exists" do
    assert_invalid "Municipality Vinodol (3) is already active", name: "Vinodol", district_name: "Nitriansky kraj", boundary_id: nil
    assert_invalid "Responsible subject MÚ Staré Mesto already exists", name: "MÚ Staré Mesto"
  end

  test "validate! rejects a district that does not exist" do
    assert_invalid "District \"Liptovský kraj\" does not exist, use one of: Banskobystrický kraj", district_name: "Liptovský kraj"
  end

  test "validate! rejects a missing DISTRICT even when only one municipality is named NAME" do
    create_inactive_municipality

    activation = build_activation(district_name: "", boundary_id: nil)

    assert_nil activation.existing_municipality
    assert_invalid "DISTRICT is missing, use one of: Banskobystrický kraj", district_name: "", boundary_id: nil
  end

  test "validate! rejects invalid and duplicate emails" do
    assert_invalid "starosta@ is not a valid email address", user_emails: "starosta@, jan.novak@nizna.sk"
    assert_invalid "USERS contains duplicate emails", user_emails: "jan.novak@nizna.sk, Jan.Novak@nizna.sk"
  end

  test "call reuses the Triage group, 700 trigger and organization left by an earlier activation and lists what to change by hand" do
    _, existing = create_inactive_municipality
    trigger = build_activation.send(:trigger_attributes, 9, existing.id).merge(id: 70, active: false)
    stub_zammad(:get, "groups", body: [
      { id: 1, name: "Incoming" },
      { id: 9, name: "Nižná", active: true, email_address_id: 1, follow_up_possible: "yes", follow_up_assignment: true }
    ])
    stub_zammad(:get, "roles", body: [
      { id: 8, name: "Portal Tech Account", group_ids: { "1" => [ "full" ], "9" => [ "full" ] } },
      { id: 3, name: "Customer", group_ids: {} },
      { id: 7, name: "Externý zodpovedný subjekt", group_ids: {} }
    ])
    stub_zammad(:get, "triggers", body: [
      trigger,
      { id: 71, name: "700 - Priradenie podnetu skupine Nižná Iná Agentka", active: true,
        condition: { "ticket.address_municipality" => { operator: "is", value: [ "Nižná" ] } } },
      { id: 72, name: "700 - Priradenie podnetu skupine Nižná Myšľa Agent Smith",
        condition: { "ticket.address_municipality" => { operator: "is", value: [ "Nižná Myšľa" ] } } },
      { id: 73, name: "700 - Priradenie podnetu skupine Nižná Iná Agentka", active: false,
        condition: { "ticket.address_municipality" => { operator: "is", value: [ "Nižná" ] } } }
    ])
    stub_zammad(:get, "organizations/search", body: [
      { id: 5, name: "Nižná", active: true, shared: false, domain_assignment: false, vip: false, member_ids: [ 80, 81 ] }
    ])
    { 80 => "starosta@nizna.sk", 81 => "stary.starosta@nizna.sk" }.each do |id, email|
      stub_zammad(:get, "users/#{id}", fixture: "zammad/user_organization_member", overrides: { id: id, login: email, email: email, organization: "Nižná" })
    end
    stub_zammad(:get, "users/search", body: [ zammad_fixture("zammad/user_organization_member").merge("id" => 80, "email" => "starosta@nizna.sk") ])
      .with(query: hash_including("query" => "starosta@nizna.sk"))
    stub_creation
    stub_zammad(:put, "users/80", body: { id: 80 })
    stub_zammad(:put, "triggers/70", body: { id: 70 })

    activation = build_activation
    plan = activation.plan

    assert_empty activation.problems
    assert_equal "Nižná, Žilinský kraj: ⚠ ready, then change 2 things by hand in Triage", plan.first
    assert_entry activation, "group", "Nižná (9)", :ok, "reuse, no changes will happen", changes: []
    assert_entry activation, "agent", "Agent Smith (3)", :ok, "gets access to the existing group", changes: [ "access to group Nižná none → full" ]
    assert_entry activation, "700 trigger", "Nižná Agent Smith (70)", :ok, "reuse, set as the activation would create it", changes: [ "active false → true" ]
    assert_entry activation, "700 trigger", "Nižná Iná Agentka (71), active", :fix, "another 700 trigger of Nižná, the activation leaves it as it is",
      fixes: [ "still assigns tickets from Nižná, resolve it (delete or deactivate it), trigger 70 is the one the activation sets up" ]
    assert_entry activation, "700 trigger", "Nižná Iná Agentka (73), inactive", :left, "inactive, left as it is"
    assert_not plan.any? { _1.include?("Nižná Myšľa") }
    assert_entry activation, "organization", "Nižná (5)", :fix, "reuse, set as the activation would create it",
      changes: [ "members starosta@nizna.sk, stary.starosta@nizna.sk → starosta@nizna.sk, stary.starosta@nizna.sk, jan.novak@nizna.sk, podatelna@nizna.sk" ],
      fixes: [ "take stary.starosta@nizna.sk (81) out of it, or add them to USERS" ]
    assert_entry activation, "user", "starosta@nizna.sk, Triage user 80", :ok, "reuse, a member of organization Nižná",
      changes: [ "roles Customer → Externý zodpovedný subjekt" ]

    assert_equal existing, activation.call

    assert_not_requested :post, zammad_url("groups"), query: hash_including({})
    assert_not_requested :post, zammad_url("triggers")
    assert_not_requested :post, zammad_url("organizations"), query: hash_including({})
    assert_requested :put, zammad_url("users/3"), query: hash_including({}), body: { "groups" => { "Incoming" => "full", "Nižná" => "full" } }
    assert_requested :put, zammad_url("triggers/70"), body: hash_including("active" => true, "name" => "700 - Priradenie podnetu skupine Nižná Agent Smith")
    assert_requested :put, zammad_url("users/80"), body: hash_including("organization_id" => 5, "roles" => [ "Externý zodpovedný subjekt" ])
    assert_equal [
      "700 trigger \"700 - Priradenie podnetu skupine Nižná Iná Agentka\" (71): still assigns tickets from Nižná, resolve it " \
        "(delete or deactivate it), trigger 70 is the one the activation sets up",
      "organization Nižná (5): take stary.starosta@nizna.sk (81) out of it, or add them to USERS"
    ], activation.triage_fixes.map(&:to_s)
    assert_equal "https://example.org/#manage/trigger/1/id%3A71", activation.triage_fixes.first.link
  end

  test "call sets the reused group and 700 trigger as it would create them, the plan shows what is there and what changes" do
    _, existing = create_inactive_municipality
    trigger = build_activation.send(:trigger_attributes, 9, 999).deep_stringify_keys
    stub_zammad(:get, "triggers", body: [ trigger.merge("id" => 70, "name" => "700 - Nižná") ])
    stub_zammad(:get, "groups", body: [
      { id: 1, name: "Incoming" },
      { id: 9, name: "Nižná", active: false, email_address_id: 2, follow_up_possible: "new_ticket", follow_up_assignment: false }
    ])
    stub_creation
    stub_zammad(:put, "groups/9", body: { id: 9 })
    stub_zammad(:put, "triggers/70", body: { id: 70 })

    activation = build_activation

    assert_entry activation, "group", "Nižná (9)", :ok, "reuse, set as the activation would create it", changes: [
      "email address id 2 → podnety@triaz.odkazprestarostu.sk (id 1)",
      "follow-up possible new_ticket → yes",
      "assignment after follow-up false → true",
      "active false → true",
      "access of role Portal Tech Account none → full"
    ]
    assert_entry activation, "700 trigger", "700 - Nižná (70)", :ok, "reuse, set as the activation would create it", changes: [
      "name 700 - Nižná → 700 - Priradenie podnetu skupine Nižná Agent Smith",
      "condition: responsible subject is Nižná (999) → Nižná (#{existing.id})",
      "action: set responsible subject Nižná (999) → Nižná (#{existing.id})"
    ]
    assert_empty activation.triage_fixes
    assert_equal "Nižná, Žilinský kraj: ✓ ready", activation.plan.first

    activation.call

    assert_requested :put, zammad_url("groups/9"),
      body: { "email_address_id" => 1, "follow_up_possible" => "yes", "follow_up_assignment" => true, "active" => true }
    assert_requested :put, zammad_url("roles/8"), body: { "group_ids" => { "1" => [ "full" ], "9" => [ "full" ] } }
    assert_requested :put, zammad_url("users/3"), query: hash_including({}), body: { "groups" => { "Incoming" => "full", "Nižná" => "full" } }
    assert_requested :put, zammad_url("triggers/70"), body: hash_including(
      "name" => "700 - Priradenie podnetu skupine Nižná Agent Smith",
      "perform" => hash_including("ticket.responsible_subject" => { "value" => { "value" => existing.id, "label" => "Nižná" } })
    )
    assert_not_requested :post, zammad_url("groups"), query: hash_including({})
    assert_not_requested :post, zammad_url("triggers")
  end

  test "plan shows the whole conditions of a 700 trigger that differ in more than the responsible subject, now and after" do
    _, existing = create_inactive_municipality
    stub_zammad(:get, "triggers", body: [ { id: 70, name: "700 - Priradenie podnetu skupine Nižná Agent Smith", active: true,
      condition: { "ticket.address_municipality" => { operator: "is", value: [ "Nižná" ] } } } ])

    changes = checklist_entry(build_activation, "700 trigger").changes.map(&:to_s)

    assert_equal "conditions ticket.address_municipality is Nižná → (ticket.action is create AND ticket.process_type is " \
      "portal_issue_verification, portal_issue_triage AND ticket.address_municipality is Nižná) OR " \
      "(ticket.responsible_subject has changed AND ticket.responsible_subject is Nižná (#{existing.id}))", changes.first
    assert_includes changes, "action: set group none → the new group"
  end

  test "plan finds the 700 trigger by an expert mode condition on the municipality" do
    stub_zammad(:get, "triggers", body: [
      { id: 72, name: "700 - Priradenie podnetu skupine Nižná Iná Agentka", active: true,
        condition: { operator: "OR", conditions: [
          { operator: "AND", conditions: [ { name: "ticket.address_municipality", operator: "is", value: [ "Nižná" ] } ] }
        ] } },
      { id: 73, name: "700 - Priradenie podnetu skupine Nižná Myšľa Agent Smith",
        condition: { operator: "OR", conditions: [
          { operator: "AND", conditions: [ { name: "ticket.address_municipality", operator: "is", value: [ "Nižná Myšľa" ] } ] }
        ] } }
    ])

    activation = build_activation

    assert_entry activation, "700 trigger", "700 - Priradenie podnetu skupine Nižná Iná Agentka (72)", :ok, "reuse, set as the activation would create it"
    assert_not activation.plan.any? { _1.include?("Nižná Myšľa") }
  end

  test "validate! rejects a user that already exists in Triage" do
    stub_zammad(:get, "users/search", body: [ zammad_fixture("zammad/user_organization_member", email: "jan.novak@nizna.sk") ])
      .with(query: hash_including("query" => "jan.novak@nizna.sk"))

    assert_invalid "Triage user jan.novak@nizna.sk already exists (77, organization: \"MÚ Staré Mesto\")"
  end

  test "validate! rejects a user who is already a responsible subject user in the portal" do
    assert_invalid "Portal user nitra@mesto.sk is already a responsible subject user", user_emails: "nitra@mesto.sk, jan.novak@nizna.sk"
  end

  test "validate! rejects missing Triage roles" do
    stub_zammad(:get, "roles", body: [ { id: 8, name: "Portal Tech Account", group_ids: {} } ])

    assert_invalid "Triage role Externý zodpovedný subjekt does not exist"
  end

  test "validate! rejects a Triage user that is not an agent" do
    stub_zammad(:get, "users/search", body: [ zammad_fixture("zammad/user_organization_member") ])
      .with(query: hash_including("query" => "referent@staremesto.sk"))

    assert_invalid "Triage user referent@staremesto.sk (Ján Referent) is not an agent", triage_agent_email: "referent@staremesto.sk"
  end

  test "validate! rejects an agent email that is not in Triage" do
    assert_invalid "Triage agent \"nobody@odkazprestarostu.sk\" does not exist", triage_agent_email: "nobody@odkazprestarostu.sk"
  end

  test "call changes nothing when invalid" do
    assert_no_difference -> { Municipality.count } do
      assert_raises(ResponsibleSubjects::BasicActivation::Invalid) { build_activation(name: "MÚ Staré Mesto").call }
    end

    assert_not_requested :post, zammad_url("users"), query: hash_including({})
  end

  test "call reuses the existing inactive municipality and responsible subject" do
    municipality, existing = create_inactive_municipality
    stub_creation

    responsible_subject = nil
    assert_no_difference -> { Municipality.count } => 0, -> { ResponsibleSubject.count } => 0 do
      responsible_subject = build_activation(boundary_id: nil).call
    end

    assert_equal existing, responsible_subject
    assert_predicate municipality.reload, :active?
    assert_predicate responsible_subject, :active?
    assert_not responsible_subject.pro
    assert_equal "starosta@nizna.sk", responsible_subject.email
    assert_equal "58", responsible_subject.external_id
    assert_requested :post, zammad_url("groups"), query: hash_including({}), body: hash_including("name" => "Nižná")
    assert_requested :post, zammad_url("triggers"), body: hash_including(
      "perform" => hash_including("ticket.responsible_subject" => { "value" => { "value" => existing.id, "label" => "Nižná" } })
    )
    assert_equal 3, User::ResponsibleSubject.where(responsible_subject: responsible_subject).count
  end

  test "call activates an archived municipality, so it is no longer archived" do
    municipality, = create_inactive_municipality
    municipality.update!(archived: true)
    stub_creation

    build_activation.call

    assert_predicate municipality.reload, :active?
    assert_not municipality.archived?
  end

  test "call links a boundary without a municipality to the existing one" do
    municipality, = create_inactive_municipality
    municipality_boundaries(:unmatched_municipality).update!(municipality: nil)
    stub_creation

    build_activation.call

    assert_equal municipality, municipality_boundaries(:unmatched_municipality).reload.municipality
  end

  test "call creates the responsible subject of an existing municipality that has none" do
    municipality, existing = create_inactive_municipality
    existing.destroy!
    stub_creation

    responsible_subject = build_activation.call

    assert_equal municipality, responsible_subject.municipality
    assert_equal "Nižná", responsible_subject.subject_name
    assert_predicate responsible_subject, :active?
  end

  test "plan describes the existing municipality, its responsible subject and its issues that are not in Triage" do
    municipality, responsible_subject = create_inactive_municipality
    not_in_triage = { triage_external_id: nil, resolution_external_id: nil }
    archived = issues_states(:archived).id
    # archived as on production, its original state is archived_state
    issues(:one).update_columns(municipality_id: municipality.id, state_id: archived, archived_state_id: issues_states(:resolved).id,
      created_at: Time.zone.local(2020, 1, 1), **not_in_triage)
    issues(:two).update_columns(responsible_subject_id: responsible_subject.id, state_id: archived, archived_state_id: issues_states(:waiting).id,
      created_at: Time.zone.local(2023, 5, 1), **not_in_triage)
    issues(:legacy1).update_columns(municipality_id: municipality.id, state_id: archived, archived_state_id: issues_states(:resolved).id,
      created_at: Time.zone.local(2019, 12, 31, 23, 59), **not_in_triage)
    # not archived, public once the municipality is active
    issues(:legacy_discussion_closed).update_columns(municipality_id: municipality.id, created_at: Time.zone.local(2018, 3, 1), **not_in_triage)
    # in Triage
    issues(:praise).update_columns(municipality_id: municipality.id, state_id: archived, created_at: Time.zone.local(2024, 1, 1))

    activation = build_activation

    assert_equal "Nižná, Žilinský kraj: ✗ cannot be activated, 1 problem", activation.plan.first
    assert_entry activation, "municipality", "Nižná (#{municipality.id}), 4 issues", :ok, "reuse", changes: [ "active false → true" ]
    assert_entry activation, "boundary", municipality_boundaries(:unmatched_municipality).id.to_s, :ok,
      "keep, already linked to Nižná (#{municipality.id})", changes: []
    assert_entry activation, "responsible subject", "Nižná (#{responsible_subject.id}), Mesto, PRO, 1 issues", :ok, "reuse", changes: [
      "email nizna@not-existing-domain.com → starosta@nizna.sk", "pro true → false", "active false → true", "external_id none → the new Triage user"
    ]
    to_import = assert_entry activation, "issues not in Triage", "2 created since 2020: Vyriešený 1, Čakajúci 1", :stop,
      "import them into Triage first (import_mode), then pass IMPORTED=1"
    assert_equal [
      "↗ http://example.com/dopyty/#{issues(:one).id}  Vyriešený, 2020",
      "↗ http://example.com/dopyty/#{issues(:two).id}  Čakajúci, 2023"
    ], to_import.details
    assert_entry activation, "issues not in Triage", "2 created before 2020: V riešení 1, Vyriešený 1", :left, "stay only in the portal"
    assert_entry activation, "issues not in Triage", "1 in another state than Archivovaný: V riešení 1", :fix,
      "check them, they are public and open to comments and changes once the municipality is active"
    assert_includes activation.problems, "2 issues of municipality Nižná created since 2020-01-01 are not in Triage, import them " \
      "(import_mode, restrict public access to Triage and the Backoffices first) and pass IMPORTED=1"

    imported = build_activation(issues_imported: true)
    assert_entry imported, "issues not in Triage", "2 created since 2020", :ok, "imported into Triage (IMPORTED=1)"
    assert_empty imported.problems
  end

  test "call refuses an existing municipality with issues to import into Triage until IMPORTED=1" do
    municipality, = create_inactive_municipality
    issues(:one).update_columns(municipality_id: municipality.id, triage_external_id: nil, resolution_external_id: nil,
      state_id: issues_states(:archived).id, archived_state_id: issues_states(:resolved).id, created_at: Time.zone.local(2020, 1, 1))
    stub_creation

    assert_raises(ResponsibleSubjects::BasicActivation::Invalid) { build_activation.call }
    assert_not_requested :post, zammad_url("users"), query: hash_including({})

    build_activation(issues_imported: true).call
    assert_predicate municipality.reload, :active?
  end

  test "plan of a new municipality lists every record as new, with the values it gets" do
    boundary_id = municipality_boundaries(:unmatched_municipality).id

    assert_equal <<~PLAN, "#{build_activation.plan.join("\n")}\n"
      Nižná, Žilinský kraj: ✓ ready

      Portal
        + municipality
            → create
                name      Nižná
                district  Žilinský kraj
                location  a point inside boundary #{boundary_id}
                active    true
        ✓ boundary
            #{boundary_id}
            ↗ http://example.com/admin/municipality_boundaries?boundary=#{boundary_id}
            → link to Nižná
                municipality  none → the new Nižná
        + responsible subject
            → create
                subject_name  Nižná
                type          Mesto
                email         starosta@nizna.sk
                pro           false
                external_id   the new Triage user
                active        true

      Triage
        + responsible subject user
            → create
                name  Nižná
                role  Zodpovedný Subjekt
        + group
            → create
                name                                Nižná
                email address                       podnety@triaz.odkazprestarostu.sk
                access of role Portal Tech Account  full
        ✓ agent
            Agent Smith (3), agent@example.org
            ↗ https://example.org/#manage/users/1/id%3A3
            → gets access to the new group
                access to group Nižná  none → full
        + 700 trigger
            700 - Priradenie podnetu skupine Nižná Agent Smith
            → create
                conditions                       (ticket.action is create AND ticket.process_type is portal_issue_verification, portal_issue_triage AND ticket.address_municipality is Nižná) OR (ticket.responsible_subject has changed AND ticket.responsible_subject is the new responsible subject)
                action: set group                the new group
                action: set owner                Agent Smith (3)
                action: set responsible subject  the new responsible subject
        + organization
            → create
                name     Nižná
                members  starosta@nizna.sk, jan.novak@nizna.sk, podatelna@nizna.sk
        + users
            + starosta@nizna.sk
              → create in Triage and the portal
                  name          starosta Nižná
                  organization  Nižná
                  roles         Externý zodpovedný subjekt
                  portal user   responsible subject user of Nižná
            + jan.novak@nizna.sk
              → create in Triage and the portal
                  name          Jan Novak
                  organization  Nižná
                  roles         Customer
                  portal user   responsible subject user of Nižná
            + podatelna@nizna.sk
              → create in Triage and the portal
                  name          podatelna Nižná
                  organization  Nižná
                  roles         Customer
                  portal user   responsible subject user of Nižná

      #{ResponsibleSubjects::Checklist::LEGEND}
    PLAN
  end

  test "plan links the records to the portal and Triage of the environment" do
    boundary_id = municipality_boundaries(:unmatched_municipality).id

    with_env("TRIAGE_ZAMMAD_PUBLIC_URL" => "https://triage.preview.example/") do
      assert_equal "https://triage.preview.example/#manage/users/1/id%3A3", checklist_entry(build_activation, "agent").link
    end
    assert_equal "https://example.org/#manage/users/1/id%3A3", checklist_entry(build_activation, "agent").link
    assert_equal "http://example.com/admin/municipality_boundaries?boundary=#{boundary_id}", checklist_entry(build_activation, "boundary").link
  end

  test "plan ends with the problems that stop the activation" do
    plan = build_activation(boundary_id: municipality_boundaries(:trencin).id).plan

    assert_equal "Nižná, Žilinský kraj: ✗ cannot be activated, 1 problem", plan.first
    assert_equal [ "Stops the activation:", "  - Municipality boundary #{municipality_boundaries(:trencin).id} already belongs to municipality Trenčín (18)" ],
      plan.last(2)
  end

  test "plan shows the municipality a boundary is linked to, even when the activation is refused" do
    activation = build_activation(boundary_id: municipality_boundaries(:trencin).id)

    assert_entry activation, "boundary", municipality_boundaries(:trencin).id.to_s, :stop, "already belongs to municipality Trenčín (18)"
    assert_includes activation.problems, "Municipality boundary #{municipality_boundaries(:trencin).id} already belongs to municipality Trenčín (18)"
  end

  test "plan warns about a boundary that contains the location of another municipality" do
    other = Municipality.create!(name: "Vyšná", district: districts(:bb_kraj), latitude: 48.5, longitude: 17.5, active: false)

    assert_entry build_activation, "boundary", "contains the location of Vyšná (#{other.id}), Banskobystrický kraj", :fix,
      "link to Nižná, check it is the boundary of Nižná, not of the municipality it contains"
  end

  test "plan without DISTRICT lists the municipalities named NAME to pick it from" do
    municipality, = create_inactive_municipality

    activation = build_activation(district_name: "", boundary_id: nil)

    assert_entry activation, "municipality", "Nižná, DISTRICT missing", :stop, "DISTRICT is missing"
    assert_entry activation, "named Nižná", "Nižná (#{municipality.id}), Žilinský kraj", :left, "pass DISTRICT=\"Žilinský kraj\" to activate it"
  end

  test "plan marks a portal user that is already a responsible subject user and one that is a citizen" do
    activation = build_activation(user_emails: "#{users(:responsible_subject).email}, #{users(:two).email}")

    assert_entry activation, "user", users(:responsible_subject).email, :stop, "already a responsible subject user of"
    citizen = assert_entry activation, "user", "#{users(:two).email}, portal user #{users(:two).id}", :new, "create in Triage"
    assert_includes citizen.changes.map(&:to_s), "portal user citizen → responsible subject user of Nižná"
    assert_equal "http://example.com/admin/users/#{users(:two).id}", citizen.link
  end

  test "validate! rejects an active existing municipality and responsible subject" do
    municipality, responsible_subject = create_inactive_municipality
    responsible_subject.update!(active: true, external_id: "58")
    municipality.update!(active: true)

    error = assert_raises(ResponsibleSubjects::BasicActivation::Invalid) { build_activation.validate! }

    assert_includes error.message, "Municipality Nižná (#{municipality.id}) is already active"
    assert_includes error.message, "Responsible subject Nižná is already active"
    assert_includes error.message, "Responsible subject Nižná already has Triage user 58"
  end

  test "validate! rejects a responsible subject named differently than the municipality" do
    _, responsible_subject = create_inactive_municipality
    responsible_subject.update!(subject_name: "Obec Nižná")

    assert_invalid "Responsible subject \"Obec Nižná\" (#{responsible_subject.id}) of municipality Nižná is not named Nižná"
  end

  test "validate! rejects a municipality with several responsible subjects or another responsible subject named NAME" do
    municipality, = create_inactive_municipality
    ResponsibleSubject.create!(subject_name: "Obec Nižná", municipality: municipality, responsible_subjects_type: responsible_subjects_types(:city), active: false)
    assert_invalid "Municipality Nižná has several Mesto responsible subjects: Nižná"

    ResponsibleSubject.where(subject_name: "Obec Nižná").update_all(municipality_id: nil, subject_name: "Nižná")
    assert_invalid "Responsible subject Nižná (#{ResponsibleSubject.last.id}) already exists, it is not the one of municipality Nižná"
  end

  test "validate! rejects a responsible subject named NAME of the municipality that is not of type Mesto" do
    _, responsible_subject = create_inactive_municipality
    responsible_subject.update!(responsible_subjects_type: responsible_subjects_types(:other))

    assert_invalid "Responsible subject Nižná (#{responsible_subject.id}) of municipality Nižná is of type \"Iný subjekt\", only Mesto is supported"
  end

  test "call leaves the other responsible subjects of the municipality as they are and lists them in the plan" do
    municipality, existing = create_inactive_municipality
    police = ResponsibleSubject.create!(subject_name: "Mestská polícia Nižná", municipality: municipality,
      responsible_subjects_type: responsible_subjects_types(:other), active: true)
    stub_creation

    activation = build_activation
    assert_entry activation, "responsible subject", "Mestská polícia Nižná (#{police.id}), Iný subjekt, BASIC, active, 0 issues", :left, "left as it is"

    assert_equal existing, activation.call
    assert_predicate police.reload, :active?
    assert_not_equal "starosta@nizna.sk", police.email
  end

  test "call activates a municipality with city parts as a whole, the 700 trigger matches the tickets of each city part" do
    municipality, = create_inactive_municipality
    municipality.update!(has_municipality_districts: true)
    sever = MunicipalityDistrict.create!(municipality:, name: "Nižná - Sever", active: false, archived: false)
    juh = MunicipalityDistrict.create!(municipality:, name: "Nižná - Juh", active: false, archived: true)
    stub_creation

    activation = build_activation
    assert_entry activation, "city part", "Nižná - Juh (#{juh.id})", :ok, "covered by Nižná, its tickets (Nižná::Nižná - Juh)",
      changes: [ "active false → true", "archived true → false" ]
    assert_entry activation, "city part", "Nižná - Sever (#{sever.id})", :ok, changes: [ "active false → true" ]
    assert_entry activation, "700 trigger", "700 - Priradenie podnetu skupine Nižná Agent Smith", :new, "create"
    assert_includes checklist_entry(activation, "700 trigger").changes.map(&:to_s).first,
      "ticket.address_municipality is Nižná::Nižná - Juh, Nižná::Nižná - Sever, Nižná"

    activation.call

    assert_requested(:post, zammad_url("triggers")) do |request|
      condition = JSON.parse(request.body).dig("condition", "conditions", 0, "conditions").find { _1["name"] == "ticket.address_municipality" }
      condition == { "name" => "ticket.address_municipality", "operator" => "is", "value" => [ "Nižná::Nižná - Juh", "Nižná::Nižná - Sever", "Nižná" ] }
    end
    assert_predicate municipality.reload, :active?
    assert_equal [ [ true, false ], [ true, false ] ], [ juh.reload, sever.reload ].map { [ _1.active, _1.archived ] }
  end

  test "call adds the city parts to a reused 700 trigger that matches only the municipality" do
    municipality, existing = create_inactive_municipality
    trigger = build_activation.send(:trigger_attributes, 9, existing.id).deep_stringify_keys
    MunicipalityDistrict.create!(municipality:, name: "Nižná - Juh")
    stub_zammad(:get, "triggers", body: [ trigger.merge("id" => 70) ])
    stub_creation
    stub_zammad(:put, "triggers/70", body: { id: 70 })

    activation = build_activation

    changes = checklist_entry(activation, "700 trigger", "(70)").changes.map(&:to_s)
    assert_includes changes, "condition: address municipality is Nižná → Nižná::Nižná - Juh, Nižná"
    assert_not changes.any? { _1.start_with?("conditions") }

    activation.call

    assert_requested(:put, zammad_url("triggers/70")) do |request|
      JSON.parse(request.body).dig("condition", "conditions", 0, "conditions", 2, "value") == [ "Nižná::Nižná - Juh", "Nižná" ]
    end
  end

  test "validate! rejects a municipality whose city parts have their own responsible subjects" do
    municipality, = create_inactive_municipality
    city_part = MunicipalityDistrict.create!(municipality:, name: "Nižná - Juh")
    responsible_subject = ResponsibleSubject.create!(subject_name: "MÚ Nižná - Juh", municipality:, municipality_district: city_part,
      responsible_subjects_type: responsible_subjects_types(:city_district), active: false)

    assert_invalid "Municipality Nižná (#{municipality.id}) has city parts with their own responsible subjects (MÚ Nižná - Juh)"
    assert_entry build_activation, "city part", "Nižná - Juh (#{city_part.id}), responsible subject MÚ Nižná - Juh (#{responsible_subject.id})",
      :stop, "has its own responsible subject"
    assert_not build_activation.plan.any? { _1.include?("left as it is") && _1.include?("MÚ Nižná - Juh") }
  end

  test "validate! looks the municipality up by NAME in DISTRICT and rejects several it cannot tell apart" do
    municipality, = create_inactive_municipality
    other = Municipality.create!(name: "Nižná", district: districts(:bb_kraj), active: false)

    assert_equal municipality, build_activation.existing_municipality
    assert_equal other, build_activation(district_name: "Banskobystrický kraj").existing_municipality

    Municipality.create!(name: "Nižná", district: districts(:za_kraj), active: false)
    assert_invalid "Several municipalities are named Nižná in Žilinský kraj: Nižná (#{municipality.id})"
  end

  test "validate! finds the municipality whatever the case of NAME and asks for its exact name" do
    municipality, = create_inactive_municipality

    activation = build_activation(name: "nižná")

    assert_equal municipality, activation.existing_municipality
    assert_invalid "Municipality Nižná (#{municipality.id}) is named differently than \"nižná\", pass NAME=\"Nižná\"", name: "nižná"
  end

  test "validate! rejects a new municipality when a responsible subject of its name exists whatever the case" do
    assert_invalid "Responsible subject mú staré mesto already exists", name: "mú staré mesto"
  end

  test "plan lists a municipality of the same name in another district and creates a new one" do
    other = Municipality.create!(name: "Nižná", district: districts(:bb_kraj), active: false)

    activation = build_activation
    activation.validate!

    assert_nil activation.existing_municipality
    assert_equal [ other ], activation.municipalities_in_other_districts
    assert_entry activation, "named Nižná in another district", "Nižná (#{other.id}), Banskobystrický kraj", :left, "left as it is"
    assert_entry activation, "municipality", nil, :new, "create"
  end

  test "validate! rejects a boundary of another municipality or another than the existing municipality's" do
    create_inactive_municipality

    assert_invalid "already belongs to municipality Trenčín", boundary_id: municipality_boundaries(:trencin).id

    other_boundary = MunicipalityBoundary.create!(boundary_kind: "municipality", boundary: municipality_boundaries(:unmatched_municipality).boundary)
    assert_invalid "Municipality Nižná already has boundary #{municipality_boundaries(:unmatched_municipality).id}, not #{other_boundary.id}",
      boundary_id: other_boundary.id
  end

  test "validate! rejects an existing municipality without a boundary when BOUNDARY_ID is missing" do
    create_inactive_municipality
    municipality_boundaries(:unmatched_municipality).update!(municipality: nil)

    assert_invalid "Municipality Nižná has no boundary, pass BOUNDARY_ID", boundary_id: nil
  end

  test "names_from_email splits meno.priezvisko, otherwise uses the municipality name as the last name" do
    activation = build_activation

    assert_equal({ firstname: "Jan", lastname: "Novak" }, activation.names_from_email("jan.novak@nizna.sk"))
    assert_equal({ firstname: "podatelna", lastname: "Nižná" }, activation.names_from_email("podatelna@nizna.sk"))
    assert_equal({ firstname: "j.n.novak", lastname: "Nižná" }, activation.names_from_email("j.n.novak@nizna.sk"))
  end

  private

  def build_activation(**overrides)
    ResponsibleSubjects::BasicActivation.new(
      boundary_id: municipality_boundaries(:unmatched_municipality).id,
      name: "Nižná",
      district_name: "žilinský kraj",
      user_emails: "starosta@nizna.sk, jan.novak@nizna.sk, podatelna@nizna.sk",
      triage_agent_email: "agent@example.org",
      client: @client,
      **overrides
    )
  end

  # what the dev seeds create (archived on production), the boundary already matched by municipality_boundaries:import_all
  def create_inactive_municipality
    municipality = Municipality.create!(name: "Nižná", district: districts(:za_kraj), latitude: 48.5, longitude: 17.5, active: false)
    municipality_boundaries(:unmatched_municipality).update!(municipality: municipality)
    responsible_subject = ResponsibleSubject.create!(
      subject_name: "Nižná", email: "nizna@not-existing-domain.com", municipality: municipality,
      responsible_subjects_type: responsible_subjects_types(:city), pro: true, active: false
    )
    [ municipality, responsible_subject ]
  end

  def assert_invalid(message, **overrides)
    error = assert_raises(ResponsibleSubjects::BasicActivation::Invalid) { build_activation(**overrides).validate! }
    assert_includes error.message, message
  end

  # Triage without anything for Nižná yet
  def stub_triage
    stub_zammad(:get, "users/3", fixture: "zammad/user_agent")
    stub_zammad(:get, "email_addresses", body: [ { id: 1, email: "podnety@triaz.odkazprestarostu.sk" } ])
    stub_zammad(:get, "roles", body: [
      { id: 8, name: "Portal Tech Account", group_ids: { "1" => [ "full" ] } },
      { id: 3, name: "Customer", group_ids: {} },
      { id: 7, name: "Externý zodpovedný subjekt", group_ids: {} }
    ])
    stub_zammad(:get, "groups", body: [ { id: 1, name: "Incoming" } ])
    stub_zammad(:get, "organizations/search", body: [])
    stub_zammad(:get, "triggers", body: [])
    stub_zammad(:get, "users/search", body: [])
    stub_zammad(:get, "users/search", body: [ zammad_fixture("zammad/user_agent") ]).with(query: hash_including("query" => "agent@example.org"))
  end

  def stub_creation
    stub_zammad(:post, "users", status: 201, body: { id: 58 }).with(body: hash_including("roles" => [ "Zodpovedný Subjekt" ]))
    stub_zammad(:post, "groups", status: 201, body: { id: 9, name: "Nižná" })
    stub_zammad(:put, "roles/8", body: { id: 8 })
    stub_zammad(:post, "organizations", status: 201, body: { id: 5, name: "Nižná" })
    stub_zammad(:put, "users/3", fixture: "zammad/user_agent")
    stub_zammad(:post, "triggers", status: 201, body: { id: 70 })

    { 59 => "starosta@nizna.sk", 60 => "jan.novak@nizna.sk", 61 => "podatelna@nizna.sk" }.each do |id, email|
      stub_zammad(:post, "users", status: 201, body: { id: id }).with(body: hash_including("email" => email))
      stub_zammad(:get, "users/#{id}", fixture: "zammad/user_organization_member",
        overrides: { id: id, login: email, email: email, organization: "Nižná" })
    end
  end
end
