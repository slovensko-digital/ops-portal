# Upgrades the active BASIC responsible subject of the municipality MUNICIPALITY_ID (activated by BasicActivation or
# downgraded by ProDowngrade, see ResponsibleSubjects::MunicipalityLookup) to PRO, with its own Backoffice, in the
# portal and in Triage.
#
# validate! checks everything up front and raises Invalid with all problems found, nothing is changed when anything is
# wrong. plan lists the changes, organization_changes those to the organization and its users, which the caller
# confirms first. call then, in order:
#   - Triage: keeps the responsible subject user, the group of the agent and the 700 trigger as they are,
#   - Triage: takes the users of the organization named after the municipality out of it, the role
#     Externý zodpovedný subjekt becomes Customer, so Triage stops emailing them about the municipality's
#     tickets, then deletes the organization, see ResponsibleSubjects::OrganizationRemoval,
#   - portal: creates the Client and the Connector::Tenant of the Backoffice, or enables those disabled by a
#     downgrade, and sets the responsible subject PRO.
# Triage changes cannot be rolled back, a failure in the middle leaves the steps already done in place.
class ResponsibleSubjects::ProUpgrade
  include ResponsibleSubjects::MunicipalityLookup
  include ResponsibleSubjects::TriageSetup
  include ResponsibleSubjects::BackofficeConnection
  include ResponsibleSubjects::OrganizationRemoval

  class Invalid < StandardError; end

  attr_reader :backoffice_url, :connector_webhook_url, :backoffice_api_token, :backoffice_webhook_secret

  def initialize(municipality_id:, backoffice_url:, connector_webhook_url:, backoffice_api_token:, backoffice_webhook_secret:, client:,
    receive_customer_activities: false, log: ->(_message) { })
    @municipality_id = municipality_id.to_s.strip
    @backoffice_url = backoffice_url.to_s.strip
    @connector_webhook_url = connector_webhook_url.to_s.strip
    @backoffice_api_token = backoffice_api_token.to_s.strip
    @backoffice_webhook_secret = backoffice_webhook_secret.to_s.strip
    @receive_customer_activities = receive_customer_activities
    @client = client
    @log = log
  end

  def validate!
    errors = portal_errors
    errors += triage_errors if errors.empty?
    raise Invalid, errors.join("\n") if errors.any?
  end

  def plan
    [
      "Triage: keep responsible subject user #{responsible_subject.external_id}, group #{name} and the 700 trigger",
      *organization_changes,
      connect_backoffice_plan(responsible_subject),
      "Portal: set responsible subject #{responsible_subject.id} PRO"
    ]
  end

  def organization_changes
    return [] unless organization

    organization_users.map { |user| "Triage: take #{user_label(user)} out of organization #{name}#{", role #{EXTERNAL_RESPONSIBLE_SUBJECT_ROLE} -> #{CUSTOMER_ROLE}" if external_responsible_subject?(user)}" } +
      [ "Triage: delete organization #{name} (#{organization.id})" ]
  end

  def call
    validate!

    remove_organization!(organization, organization_users) if organization

    tenant = ActiveRecord::Base.transaction do
      tenant = connect_backoffice!(responsible_subject)
      responsible_subject.update!(pro: true)
      tenant
    end
    @log.call("Portal: Client #{tenant.ops_api_subject_identifier}, Connector::Tenant #{tenant.id}, " \
      "responsible subject #{responsible_subject.id} is PRO")

    tenant
  end

  def responsible_subject
    existing_responsible_subject
  end

  # the agent is needed only to create the group and the trigger, which an upgrade keeps
  def triage_agent_email
    nil
  end

  private

  def portal_errors
    errors = []
    if municipality.nil?
      errors << municipality_lookup_error
    elsif responsible_subject.nil?
      errors << "#{responsible_subject_lookup_error}, activate it with responsible_subjects:activate_pro"
    elsif responsible_subject_name_error(responsible_subject)
      errors << responsible_subject_name_error(responsible_subject)
    elsif responsible_subject.pro?
      errors << "Responsible subject #{name} is already PRO"
    elsif !responsible_subject.active?
      errors << "Responsible subject #{name} is not active, activate it with responsible_subjects:activate_pro"
    elsif responsible_subject.external_id.blank?
      errors << "Responsible subject #{name} has no Triage user"
    end

    errors + backoffice_errors(responsible_subject)
  end

  def triage_errors
    errors = existing_triage_setup_errors
    errors << "Triage responsible subject user #{responsible_subject.external_id} does not exist" unless @client.find_user(responsible_subject.external_id)
    errors << "Triage role #{CUSTOMER_ROLE} does not exist" if organization && !@client.find_role_by_name(CUSTOMER_ROLE)
    errors
  end

  def organization
    return @organization if defined?(@organization)

    @organization = @client.find_organization_by_name(name)
  end

  def organization_users
    @organization_users ||= fetch_organization_users(organization)
  end
end
