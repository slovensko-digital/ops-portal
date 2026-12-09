require "test_helper"
require "test_helpers/zammad_helper"

class ResponsibleSubjects::BasicActivationTest < ActiveSupport::TestCase
  include ZammadHelper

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

  test "validate! rejects a Triage group, organization or trigger that already exists" do
    stub_zammad(:get, "groups", body: [ { id: 9, name: "Nižná" } ])
    stub_zammad(:get, "organizations/search", body: [ { id: 5, name: "Nižná" } ])
    stub_zammad(:get, "triggers", body: [
      { id: 70, name: "700 - Priradenie podnetu skupine Nižná Iná Agentka",
        condition: { "ticket.address_municipality" => { operator: "is", value: [ "Nižná" ] } } },
      { id: 71, name: "700 - Priradenie podnetu skupine Nižná Myšľa Agent Smith",
        condition: { "ticket.address_municipality" => { operator: "is", value: [ "Nižná Myšľa" ] } } }
    ])

    error = assert_raises(ResponsibleSubjects::BasicActivation::Invalid) { build_activation.validate! }

    assert_includes error.message, "Triage group Nižná already exists"
    assert_includes error.message, "Triage organization Nižná already exists"
    assert_includes error.message, "Triage trigger \"700 - Priradenie podnetu skupine Nižná Iná Agentka\" (70) already exists"
    assert_not_includes error.message, "Nižná Myšľa"
  end

  test "validate! rejects a trigger with an expert mode condition on the municipality" do
    stub_zammad(:get, "triggers", body: [
      { id: 72, name: "700 - Priradenie podnetu skupine Nižná Iná Agentka",
        condition: { operator: "OR", conditions: [
          { operator: "AND", conditions: [ { name: "ticket.address_municipality", operator: "is", value: [ "Nižná" ] } ] }
        ] } },
      { id: 73, name: "700 - Priradenie podnetu skupine Nižná Myšľa Agent Smith",
        condition: { operator: "OR", conditions: [
          { operator: "AND", conditions: [ { name: "ticket.address_municipality", operator: "is", value: [ "Nižná Myšľa" ] } ] }
        ] } }
    ])

    error = assert_raises(ResponsibleSubjects::BasicActivation::Invalid) { build_activation.validate! }

    assert_includes error.message, "Triage trigger \"700 - Priradenie podnetu skupine Nižná Iná Agentka\" (72) already exists"
    assert_not_includes error.message, "Nižná Myšľa"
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

    plan = build_activation.plan

    assert_line plan, "municipality", "exists", "Nižná (#{municipality.id}), Žilinský kraj, inactive, " \
      "boundary #{municipality_boundaries(:unmatched_municipality).id}, 4 issues", "→ reuse, activated at the end"
    assert_line plan, "boundary", "exists", "#{municipality_boundaries(:unmatched_municipality).id}, linked to Nižná (#{municipality.id}), Žilinský kraj → keep"
    assert_line plan, "responsible subject", "exists", "Nižná (#{responsible_subject.id}), #{responsible_subjects_types(:city).name}, inactive, PRO, " \
      "email nizna@not-existing-domain.com, no portal users, 1 issues", "→ reuse, email starosta@nizna.sk, BASIC, activated at the end"
    assert_line plan, "issues to import", "exists", "2 created since 2020-01-01, not in Triage, original states Vyriešený 1, Čakajúci 1",
      "→ ✗ import them into Triage (import_mode) first, then pass IMPORTED=1"
    assert_line plan, "issues before 2020", "exists", "2 created before 2020-01-01, not in Triage, original states V riešení 1, Vyriešený 1",
      "→ not imported, stay only in the portal"
    assert_line plan, "issues not archived", "exists", "1 in another state than Archivovaný, not in Triage, original states V riešení 1",
      "→ ⚠ public and open to comments and changes once it is active"
    assert_includes build_activation.problems, "2 issues of municipality Nižná created since 2020-01-01 are not in Triage, import them " \
      "(import_mode, restrict public access to Triage and the Backoffices first) and pass IMPORTED=1"

    assert_line build_activation(issues_imported: true).plan, "issues to import", "exists", "2 created since 2020-01-01", "→ imported into Triage (IMPORTED=1)"
    assert_empty build_activation(issues_imported: true).problems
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

  test "plan of a new municipality lists every record as new" do
    plan = build_activation.plan

    assert_equal [ "Portal", "Triage" ], plan.reject { _1.start_with?(" ") }
    assert_line plan, "municipality", "new", "Nižná, Žilinský kraj → create, activated at the end"
    assert_line plan, "boundary", "exists", "#{municipality_boundaries(:unmatched_municipality).id}, not linked to any municipality → link to Nižná"
    assert_line plan, "responsible subject", "new", "Nižná, Mesto → create, email starosta@nizna.sk, BASIC, activated at the end"
    assert_line plan, "responsible subject user", "new", "Nižná, role Zodpovedný Subjekt → create"
    assert_line plan, "group", "new", "Nižná, email podnety@triaz.odkazprestarostu.sk, role Portal Tech Account → create"
    assert_line plan, "agent", "exists", "Agent Smith (3), agent@example.org → gets group Nižná"
    assert_line plan, "700 trigger", "new", "700 - Priradenie podnetu skupine Nižná Agent Smith → create"
    assert_line plan, "organization", "new", "Nižná → create"
    assert_line plan, "user", "new", "starosta@nizna.sk (starosta Nižná), Externý zodpovedný subjekt → create in Triage and the portal"
    assert_line plan, "user", "new", "jan.novak@nizna.sk (Jan Novak), Customer → create in Triage and the portal"
    assert_not plan.any? { _1.include?("✗") }
  end

  test "plan marks the Triage group, organization and 700 trigger that already exist" do
    stub_zammad(:get, "groups", body: [ { id: 1, name: "Incoming" }, { id: 12, name: "Nižná" } ])
    stub_zammad(:get, "organizations/search", body: [ { id: 6, name: "Nižná" } ])
    stub_zammad(:get, "triggers", body: [ {
      id: 37, name: "700 - Priradenie podnetu skupine Nižná Jozef Mak", active: false,
      condition: { "ticket.address_municipality" => { "operator" => "is", "value" => [ "Nižná" ] } }
    } ])

    activation = build_activation

    assert_line activation.plan, "group", "exists", "Nižná (12) → ✗ already exists"
    assert_line activation.plan, "organization", "exists", "Nižná (6) → ✗ already exists"
    assert_line activation.plan, "700 trigger", "exists", "700 - Priradenie podnetu skupine Nižná Jozef Mak (37, inactive) → ✗ already exists"
    assert_includes activation.problems, "Triage group Nižná already exists"
  end

  test "plan shows the municipality a boundary is linked to, even when the activation is refused" do
    activation = build_activation(boundary_id: municipality_boundaries(:trencin).id)

    assert_line activation.plan, "boundary", "exists", "#{municipality_boundaries(:trencin).id}, linked to Trenčín (18), " \
      "#{municipalities(:trencin).district.name} → ✗ belongs to another municipality"
    assert_includes activation.problems, "Municipality boundary #{municipality_boundaries(:trencin).id} already belongs to municipality Trenčín (18)"
  end

  test "plan warns about a boundary that contains the location of another municipality" do
    other = Municipality.create!(name: "Vyšná", district: districts(:bb_kraj), latitude: 48.5, longitude: 17.5, active: false)

    assert_line build_activation.plan, "boundary", "exists", "not linked to any municipality, contains the location of Vyšná (#{other.id}), " \
      "Banskobystrický kraj → link to Nižná ⚠ check it is the boundary of Nižná"
  end

  test "plan without DISTRICT lists the municipalities named NAME to pick it from" do
    municipality, = create_inactive_municipality

    activation = build_activation(district_name: "", boundary_id: nil)

    assert_line activation.plan, "municipality", "?", "Nižná, DISTRICT missing → ✗ see the problems below"
    assert_line activation.plan, "same name", "exists", "Nižná (#{municipality.id}), Žilinský kraj", "→ pass its DISTRICT to activate it"
  end

  test "plan marks a portal user that is already a responsible subject user and one that is a citizen" do
    activation = build_activation(user_emails: "#{users(:responsible_subject).email}, #{users(:two).email}")

    assert_line activation.plan, "user", "exists", "#{users(:responsible_subject).email}", "→ ✗ already a responsible subject user"
    assert_line activation.plan, "user", "exists", "portal citizen #{users(:two).id} → create in Triage, the portal user becomes a responsible subject user"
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
    assert_line activation.plan, "other responsible subject", "exists", "Mestská polícia Nižná (#{police.id}), Iný subjekt, active, BASIC, " \
      "email none, no portal users, 0 issues, created #{police.created_at.to_date} → left as it is"

    assert_equal existing, activation.call
    assert_predicate police.reload, :active?
    assert_not_equal "starosta@nizna.sk", police.email
  end

  test "validate! rejects a municipality with city parts" do
    municipality, = create_inactive_municipality
    municipality.update!(has_municipality_districts: true)

    assert_invalid "Municipality Nižná (#{municipality.id}) has city parts"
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
    assert_line activation.plan, "same name, other district", "exists", "Nižná (#{other.id}), Banskobystrický kraj, inactive", "→ left as it is"
    assert_line activation.plan, "municipality", "new", "Nižná, Žilinský kraj → create"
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

  # a checklist line of the record in the state whose description and action include every part
  def assert_line(plan, record, state, *parts)
    lines = plan.select { _1.start_with?("  #{record.ljust(27)}#{state.ljust(8)}") }
    assert lines.any? { |line| parts.all? { line.include?(_1) } }, "No #{record} #{state} line with #{parts.inspect} in:\n#{plan.join("\n")}"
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
