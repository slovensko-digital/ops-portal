# Activates a municipality as a BASIC (pro: false) responsible subject in the portal and in Triage.
#
# plan lists every record it touches, existing or new, and what it changes (see ResponsibleSubjects::Checklist),
# problems lists what stops it. validate! checks everything up front and raises Invalid with all problems found, nothing is created
# when anything is wrong. call then creates, in order:
#   - portal: the municipality at the boundary in its district (kraj) and its responsible subject, both inactive, or
#     reuses the existing inactive ones (see ResponsibleSubjects::MunicipalitySetup), the responsible subject's email is
#     the first user's,
#   - Triage: the responsible subject user, a group for the agent and an organization for the users, both
#     named after the municipality, the 700 trigger assigning portal tickets from the municipality and its city parts
#     to the agent,
#   - Triage: the users of the organization, each also created as User::ResponsibleSubject in the portal,
#     the first one is notified about the municipality's tickets as the external responsible subject
#     (Triage finds the recipients by the organization named after the ticket's responsible subject),
#     the others are customers replying to issues,
#   - portal: activates the municipality, its city parts and the responsible subject.
# A group, 700 trigger or organization a municipality activated before left in Triage is reused and set as the
# activation would create it, triage_fixes lists what to resolve by hand: the other active 700 triggers, members of the
# organization who are not among the users.
# Triage changes cannot be rolled back, a failure in the middle leaves the steps already done in place.
class ResponsibleSubjects::BasicActivation
  include ResponsibleSubjects::MunicipalitySetup
  include ResponsibleSubjects::OrganizationSetup
  include ResponsibleSubjects::TriageSetup

  class Invalid < StandardError; end

  attr_reader :name, :district_name, :user_emails, :triage_agent_email

  def initialize(boundary_id:, name:, district_name:, user_emails:, triage_agent_email:, client:, issues_imported: false,
    log: ->(_message) { })
    @issues_imported = issues_imported
    @boundary_id = boundary_id
    @name = name.to_s.strip
    @district_name = district_name.to_s.strip
    @user_emails = parse_user_emails(user_emails)
    @triage_agent_email = triage_agent_email.to_s.strip
    @client = client
    @log = log
  end

  def validate!
    raise Invalid, problems.join("\n") if problems.any?
  end

  def problems
    @problems ||= portal_errors + triage_errors
  end

  # the lines of the checklist, see ResponsibleSubjects::Checklist
  def plan
    render_checklist(checklist_title, checklist_sections, problems:, fixes: triage_fixes)
  end

  # what to resolve by hand in Triage (ResponsibleSubjects::Checklist::Fix): the municipality's other active 700 triggers and
  # the members of the existing organization who are not among the users
  def triage_fixes
    return [] if name.blank?

    triage_setup_fixes + organization_fixes
  end

  def call
    validate!

    municipality, responsible_subject = prepare_portal_records(email: email, pro: false)
    create_triage_responsible_subject!(responsible_subject)
    group_id = reuse_or_create_group!
    reuse_or_create_trigger!(group_id, responsible_subject)
    create_organization_with_users!(organization_id: triage_organization&.id, existing_users: organization_members_among_users)

    ActiveRecord::Base.transaction { activate_portal_records!(municipality, responsible_subject) }
    @log.call("Portal: municipality #{municipality.id} and responsible subject #{responsible_subject.id} activated")

    responsible_subject
  end

  private

  def checklist_sections
    {
      "Portal" => portal_headings(email: email, pro: false),
      "Triage" => [ *triage_headings(existing_responsible_subject), *organization_headings ]
    }
  end

  def portal_errors
    errors = municipality_errors + user_emails_errors

    user_emails.each do |user_email|
      user = User.find_by(email: user_email)
      next unless user.is_a?(User::ResponsibleSubject)
      # a user of the reused organization, linked to the responsible subject when it was activated before
      next if existing_responsible_subject && user.responsible_subject == existing_responsible_subject

      errors << "Portal user #{user_email} is already a responsible subject user"
    end

    errors
  end

  def triage_errors
    errors = agent_errors + new_triage_setup_errors + organization_role_errors

    triage_users.each do |user_email, user|
      next if user.nil? || organization_member?(user)

      errors << "Triage user #{user_email} already exists (#{user.id}, organization: #{user.organization.inspect})"
    end

    errors
  end
end
