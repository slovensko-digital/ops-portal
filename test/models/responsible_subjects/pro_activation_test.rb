require "test_helper"
require "test_helpers/zammad_helper"
require "test_helpers/checklist_helper"

class ResponsibleSubjects::ProActivationTest < ActiveSupport::TestCase
  include ZammadHelper
  include ChecklistHelper

  setup do
    @client = ZammadApiClient.new(url: ENV.fetch("TRIAGE_ZAMMAD_URL"), http_token: "token")
    stub_triage
  end

  test "call creates the municipality, the responsible subject, their Triage setup without an organization and the Backoffice connection" do
    stub_creation

    tenant = build_activation.call

    municipality = Municipality.find_by!(name: "Nižná")
    assert_predicate municipality, :active?
    assert_equal districts(:za_kraj), municipality.district
    assert_equal municipality, municipality_boundaries(:unmatched_municipality).reload.municipality

    responsible_subject = ResponsibleSubject.find_by!(subject_name: "Nižná")
    assert_predicate responsible_subject, :active?
    assert responsible_subject.pro
    assert_nil responsible_subject.email
    assert_equal "58", responsible_subject.external_id

    client = responsible_subject.clients.sole
    assert_predicate client, :active?
    assert_equal "http://localhost:3000/connector/webhook", client.url
    assert_predicate tenant, :active?
    assert_equal "Nižná", tenant.name
    assert_equal "http://localhost:8081/", tenant.backoffice_url
    assert_equal [ "api-token", "webhook-secret" ], [ tenant.backoffice_api_token, tenant.backoffice_webhook_secret ]
    assert_equal client.id, tenant.ops_api_subject_identifier
    assert_equal OpenSSL::PKey::EC.new(tenant.ops_api_token_private_key).public_to_pem, client.api_token_public_key
    assert_equal OpenSSL::PKey::EC.new(client.webhook_private_key).public_to_pem, tenant.ops_webhook_public_key

    assert_requested :post, zammad_url("users"), query: hash_including({}), body: hash_including("roles" => [ "Zodpovedný Subjekt" ])
    assert_requested :post, zammad_url("groups"), query: hash_including({}), body: hash_including("name" => "Nižná")
    assert_requested :post, zammad_url("triggers"), body: hash_including(
      "name" => "700 - Priradenie podnetu skupine Nižná Agent Smith",
      "perform" => hash_including("ticket.group_id" => { "value" => 9 })
    )
    assert_not_requested :post, zammad_url("organizations"), query: hash_including({})
    assert_requested :post, zammad_url("users"), query: hash_including({}), times: 1
  end

  test "call reuses the existing inactive municipality and responsible subject as PRO" do
    municipality = Municipality.create!(name: "Nižná", district: districts(:za_kraj), latitude: 48.5, longitude: 17.5, active: false)
    municipality_boundaries(:unmatched_municipality).update!(municipality: municipality)
    existing = ResponsibleSubject.create!(
      subject_name: "Nižná", email: "nizna@not-existing-domain.com", municipality: municipality,
      responsible_subjects_type: responsible_subjects_types(:city), pro: false, active: false
    )
    stub_creation

    assert_no_difference -> { ResponsibleSubject.count } do
      build_activation(boundary_id: nil).call
    end

    assert_predicate municipality.reload, :active?
    assert_predicate existing.reload, :active?
    assert existing.pro
    assert_equal 1, existing.clients.count
  end

  test "call reuses the Triage group and 700 trigger left by an earlier activation and removes the organization" do
    stub_zammad(:get, "groups", body: [
      { id: 9, name: "Nižná", active: true, email_address_id: 1, follow_up_possible: "yes", follow_up_assignment: true }
    ])
    stub_zammad(:get, "roles", body: [ { id: 8, name: "Portal Tech Account", group_ids: { "9" => [ "full" ] } }, { id: 3, name: "Customer", group_ids: {} } ])
    stub_zammad(:get, "organizations/search", body: [ { id: 5, name: "Nižná" } ])
    stub_zammad(:get, "organizations/5", body: { id: 5, name: "Nižná", member_ids: [ 59 ] })
    stub_zammad(:get, "users/59", fixture: "zammad/user_organization_member",
      overrides: { id: 59, login: "starosta@nizna.sk", email: "starosta@nizna.sk", organization: "Nižná", roles: [ "Externý zodpovedný subjekt" ] })
    stub_zammad(:put, "users/59", body: { id: 59 })
    stub_zammad(:delete, "organizations/5", body: {})
    trigger = build_activation.send(:trigger_attributes, 9, 999).merge(id: 70)
    stub_zammad(:get, "triggers", body: [ trigger ])
    stub_zammad(:put, "triggers/70", body: { id: 70 })
    stub_creation

    activation = build_activation
    assert_empty activation.problems
    assert_entry activation, "organization", "Nižná (5)", :fix, "a PRO municipality has none",
      changes: [ "starosta@nizna.sk (59) member, Externý zodpovedný subjekt → not a member, Customer" ]
    assert_entry activation, "Client and Tenant", nil, :new, "create",
      changes: [ "Backoffice http://localhost:8081/", "webhook http://localhost:3000/connector/webhook", "receive customer activities false" ]

    activation.call
    responsible_subject = activation.responsible_subject

    assert_not_requested :post, zammad_url("groups"), query: hash_including({})
    assert_not_requested :post, zammad_url("triggers")
    assert_requested :put, zammad_url("triggers/70"), body: hash_including(
      "perform" => hash_including("ticket.responsible_subject" => { "value" => { "value" => responsible_subject.id, "label" => "Nižná" } })
    )
    assert_requested :put, zammad_url("users/59"), body: { "organization_id" => nil, "roles" => [ "Customer" ] }
    assert_requested :delete, zammad_url("organizations/5"), query: hash_including({})
    assert_empty activation.triage_fixes
  end

  test "validate! points an active BASIC responsible subject to upgrade_to_pro" do
    responsible_subject = responsible_subjects(:pro)
    responsible_subject.update!(pro: false)

    assert_invalid "Responsible subject Mesto Malacky is active as BASIC, make it PRO with responsible_subjects:upgrade_to_pro", name: "Mesto Malacky"
  end

  test "validate! rejects an existing Tenant, invalid URLs and a missing token or secret" do
    Connector::Tenant.create!(name: "Nižná")

    error = assert_raises(ResponsibleSubjects::ProActivation::Invalid) do
      build_activation(backoffice_url: "localhost:8081", backoffice_api_token: " ", backoffice_webhook_secret: "").validate!
    end

    assert_includes error.message, "Connector::Tenant Nižná"
    assert_includes error.message, "BACKOFFICE_URL \"localhost:8081\" is not an http(s) URL"
    assert_includes error.message, "BACKOFFICE_API_TOKEN is missing"
    assert_includes error.message, "BACKOFFICE_WEBHOOK_SECRET is missing"
  end

  test "validate! rejects a missing agent" do
    assert_invalid "Triage agent \"nobody@odkazprestarostu.sk\" does not exist", triage_agent_email: "nobody@odkazprestarostu.sk"
  end

  private

  def build_activation(**overrides)
    ResponsibleSubjects::ProActivation.new(
      boundary_id: municipality_boundaries(:unmatched_municipality).id,
      name: "Nižná",
      district_name: "žilinský kraj",
      triage_agent_email: "agent@example.org",
      backoffice_url: "http://localhost:8081/",
      connector_webhook_url: "http://localhost:3000/connector/webhook",
      backoffice_api_token: "api-token",
      backoffice_webhook_secret: "webhook-secret",
      client: @client,
      **overrides
    )
  end

  def assert_invalid(message, **overrides)
    error = assert_raises(ResponsibleSubjects::ProActivation::Invalid) { build_activation(**overrides).validate! }
    assert_includes error.message, message
  end

  # Triage without anything for Nižná yet
  def stub_triage
    stub_zammad(:get, "users/3", fixture: "zammad/user_agent")
    stub_zammad(:get, "email_addresses", body: [ { id: 1, email: "podnety@triaz.odkazprestarostu.sk" } ])
    stub_zammad(:get, "roles", body: [ { id: 8, name: "Portal Tech Account", group_ids: { "1" => [ "full" ] } } ])
    stub_zammad(:get, "groups", body: [ { id: 1, name: "Incoming" } ])
    stub_zammad(:get, "organizations/search", body: [])
    stub_zammad(:get, "triggers", body: [])
    stub_zammad(:get, "users/search", body: [])
    stub_zammad(:get, "users/search", body: [ zammad_fixture("zammad/user_agent") ]).with(query: hash_including("query" => "agent@example.org"))
  end

  def stub_creation
    stub_zammad(:post, "users", status: 201, body: { id: 58 })
    stub_zammad(:post, "groups", status: 201, body: { id: 9, name: "Nižná" })
    stub_zammad(:put, "roles/8", body: { id: 8 })
    stub_zammad(:put, "users/3", fixture: "zammad/user_agent")
    stub_zammad(:post, "triggers", status: 201, body: { id: 70 })
  end
end
