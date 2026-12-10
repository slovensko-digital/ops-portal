# Activates a municipality as a PRO (pro: true) responsible subject, with its own Backoffice, in the portal and in
# Triage. A BASIC responsible subject becomes PRO by ProUpgrade.
#
# plan lists every record it touches, existing or new, and what it changes (see ResponsibleSubjects::Checklist),
# problems lists what stops it. validate! checks everything up front and raises Invalid with all problems found, nothing is created when anything is
# wrong. call then creates, in order:
#   - portal: the municipality at the boundary in its district (kraj) and its responsible subject, both inactive, or
#     the existing inactive ones (see ResponsibleSubjects::MunicipalitySetup),
#   - Triage: the responsible subject user, a group for the agent named after the municipality and the 700 trigger
#     assigning portal tickets from the municipality to the agent. No organization and no users, the municipality
#     works its tickets in the Backoffice,
#   - portal: the Client and the Connector::Tenant of the Backoffice, then activates the municipality and the
#     responsible subject.
# A group or 700 trigger a municipality activated before left in Triage is reused and set as the activation would create
# it, triage_fixes lists the other active 700 triggers to resolve by hand. An organization left there is removed, a PRO
# municipality doesn't have one (ResponsibleSubjects::OrganizationRemoval).
# Triage changes cannot be rolled back, a failure in the middle leaves the steps already done in place.
class ResponsibleSubjects::ProActivation
  include ResponsibleSubjects::MunicipalitySetup
  include ResponsibleSubjects::TriageSetup
  include ResponsibleSubjects::BackofficeConnection
  include ResponsibleSubjects::OrganizationRemoval

  class Invalid < StandardError; end

  attr_reader :name, :district_name, :triage_agent_email, :backoffice_url, :connector_webhook_url, :backoffice_api_token,
    :backoffice_webhook_secret

  def initialize(boundary_id:, name:, district_name:, triage_agent_email:, backoffice_url:, connector_webhook_url:,
    backoffice_api_token:, backoffice_webhook_secret:, client:, receive_customer_activities: false,
    issues_imported: false, log: ->(_message) { })
    @issues_imported = issues_imported
    @boundary_id = boundary_id
    @name = name.to_s.strip
    @district_name = district_name.to_s.strip
    @triage_agent_email = triage_agent_email.to_s.strip
    @backoffice_url = backoffice_url.to_s.strip
    @connector_webhook_url = connector_webhook_url.to_s.strip
    @backoffice_api_token = backoffice_api_token.to_s.strip
    @backoffice_webhook_secret = backoffice_webhook_secret.to_s.strip
    @receive_customer_activities = receive_customer_activities
    @client = client
    @log = log
  end

  def problems
    @problems ||= portal_errors + triage_errors
  end

  def validate!
    raise Invalid, problems.join("\n") if problems.any?
  end

  # the lines of the checklist, see ResponsibleSubjects::Checklist
  def plan
    render_checklist(checklist_title, checklist_sections, problems:, fixes: triage_fixes)
  end

  # what to resolve by hand in Triage (ResponsibleSubjects::Checklist::Fix), the municipality's other active 700 triggers
  def triage_fixes
    return [] if name.blank?

    triage_setup_fixes
  end

  def call
    validate!

    municipality, responsible_subject = prepare_portal_records(email: nil, pro: true)
    create_triage_responsible_subject!(responsible_subject)
    group_id = reuse_or_create_group!
    reuse_or_create_trigger!(group_id, responsible_subject)
    remove_organization!(triage_organization, organization_users) if triage_organization

    tenant = ActiveRecord::Base.transaction do
      tenant = connect_backoffice!(responsible_subject)
      activate_portal_records!(municipality, responsible_subject)
      tenant
    end
    @log.call("Portal: Client #{tenant.ops_api_subject_identifier}, Connector::Tenant #{tenant.id}, " \
      "municipality #{municipality.id} and responsible subject #{responsible_subject.id} activated as PRO")

    tenant
  end

  def responsible_subject
    ResponsibleSubject.find_by(subject_name: name) if name.present?
  end

  private

  def checklist_sections
    {
      "Portal" => [ *portal_headings(email: nil, pro: true), backoffice_heading ],
      "Triage" => [ *triage_headings(existing_responsible_subject), organization_heading ]
    }
  end

  def backoffice_heading
    tenant = Connector::Tenant.find_by(name: name) if name.present?
    entry = if tenant
      checklist_entry(:stop, "Connector::Tenant #{name} (#{tenant.id}), #{tenant.status}", action: "already exists")
    else
      checklist_entry(:new, action: "create", changes: [
        Value.new("Backoffice", backoffice_url),
        Value.new("webhook", connector_webhook_url),
        Value.new("receive customer activities", @receive_customer_activities)
      ])
    end
    checklist_heading("Client and Tenant", entry)
  end

  # a PRO municipality has none, it works its tickets in the Backoffice, see ResponsibleSubjects::OrganizationRemoval
  def organization_heading
    return unless triage_organization

    changes = organization_users.map do |user|
      Change.new("#{user.email.presence || user.login} (#{user.id})", "member, #{Array(user.roles).join(", ")}",
        "not a member, #{roles_out_of_organization(user).join(", ")}")
    end
    checklist_heading("organization", checklist_entry(:fix, "#{name} (#{triage_organization.id})",
      link: triage_link(:organizations, triage_organization.id),
      action: [ "a PRO municipality has none, check that its users are to be taken out of it",
        "delete it, or deactivate it when Triage refuses (tickets still belong to it)" ],
      changes:))
  end

  def organization_users
    @organization_users ||= fetch_organization_users(triage_organization)
  end

  def portal_errors
    errors = municipality_errors + backoffice_errors(nil)
    if responsible_subject&.active? && !responsible_subject.pro?
      errors << "Responsible subject #{name} is active as BASIC, make it PRO with responsible_subjects:upgrade_to_pro"
    end
    errors
  end

  def triage_errors
    errors = agent_errors + new_triage_setup_errors
    errors << "Triage role #{CUSTOMER_ROLE} does not exist" if triage_organization && !@client.find_role_by_name(CUSTOMER_ROLE)
    errors
  end

  def triage_organization
    @triage_organization = @client.find_organization_by_name(name) if !defined?(@triage_organization) && name.present?
    @triage_organization
  end
end
