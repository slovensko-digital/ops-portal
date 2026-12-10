# The Triage organization of a BASIC municipality shared by BasicActivation and ProDowngrade: the organization named
# after the municipality and its users, each also a User::ResponsibleSubject in the portal. Triage notifies the
# organization's users with role Externý zodpovedný subjekt about the municipality's tickets (it finds them by the
# organization named after the ticket's responsible subject), the first of the users gets it, the others are
# customers replying to issues.
#
# An organization a municipality activated before left in Triage is reused, organizations can't be deleted in Triage:
# the activation sets it as it would create it (organization_update) and reuses its members that are among the users,
# organization_fixes lists those that are not, to take out of it by hand.
#
# Expects name, user_emails and @client (ZammadApiClient with an admin token).
module ResponsibleSubjects::OrganizationSetup
  include ResponsibleSubjects::Checklist

  CUSTOMER_ROLE = "Customer"
  EXTERNAL_RESPONSIBLE_SUBJECT_ROLE = "Externý zodpovedný subjekt"
  # the names of the organization's attributes in the checklist
  ORGANIZATION_ATTRIBUTE_NAMES = { active: "active", shared: "shared", domain_assignment: "domain assignment", vip: "VIP" }.freeze

  # the responsible subject's email, the first user
  def email
    user_emails.first
  end

  def roles_for(user_email)
    user_email == email ? [ EXTERNAL_RESPONSIBLE_SUBJECT_ROLE ] : [ CUSTOMER_ROLE ]
  end

  # meno.priezvisko@obec.sk is Meno Priezvisko, any other address is <local part> <municipality name>
  def names_from_email(user_email)
    parts = user_email.split("@").first.split(".")
    return { firstname: parts.first.capitalize, lastname: parts.last.capitalize } if parts.size == 2 && parts.all?(&:present?)

    { firstname: user_email.split("@").first, lastname: name }
  end

  private

  # the organization and its users, existing or new, with what the activation changes and what to change by hand, see
  # ResponsibleSubjects::Checklist
  def organization_headings
    [ organization_heading, checklist_heading("user", user_emails.map { user_entry(_1) }) ]
  end

  def organization_heading
    entry = if triage_organization
      fixes = organization_fixes
      members = organization_members.map { _1.email || _1.login }
      after = members + user_emails.reject { |user_email| members.any? { user_email.casecmp?(_1.to_s) } }
      changes = organization_changes + (members == after ? [] : [ Change.new("members", members, after) ])
      checklist_entry(fixes.any? ? :fix : :ok, "#{name} (#{triage_organization.id})", link: triage_link(:organizations, triage_organization.id),
        action: reuse_action(organization_changes), changes:, fixes:)
    elsif name.present?
      checklist_entry(:new, action: "create", changes: [ Value.new("name", name), Value.new("members", user_emails) ])
    end
    checklist_heading("organization", entry)
  end

  def user_entry(user_email)
    triage_user = triage_users[user_email]
    portal_user = User.find_by(email: user_email)
    admin_link = (portal_link(:admin_user_url, portal_user) if portal_user)
    new_values = [
      Value.new("name", names_from_email(user_email).values.join(" ")),
      Value.new("organization", name),
      Value.new("roles", roles_for(user_email))
    ]

    if triage_user && organization_member?(triage_user)
      roles = (Array(triage_user.roles) - [ CUSTOMER_ROLE, EXTERNAL_RESPONSIBLE_SUBJECT_ROLE ]) + roles_for(user_email)
      changes = Array(triage_user.roles).sort == roles.sort ? [] : [ Change.new("roles", triage_user.roles, roles) ]
      checklist_entry(:ok, "#{user_email}, Triage user #{triage_user.id}", link: triage_link(:users, triage_user.id),
        action: "reuse, a member of organization #{name}", changes:)
    elsif triage_user
      checklist_entry(:stop, "#{user_email}, Triage user #{triage_user.id}", link: triage_link(:users, triage_user.id),
        action: "already exists in Triage, organization #{triage_user.organization.inspect}")
    elsif reused_responsible_subject_user?(portal_user)
      checklist_entry(:new, "#{user_email}, portal user #{portal_user.id} of #{name}", link: admin_link, action: "create in Triage",
        changes: new_values)
    elsif portal_user.is_a?(User::ResponsibleSubject)
      checklist_entry(:stop, "#{user_email}, portal user #{portal_user.id}", link: admin_link,
        action: "already a responsible subject user of #{portal_user.responsible_subject&.subject_name.inspect}")
    elsif portal_user
      checklist_entry(:new, "#{user_email}, portal user #{portal_user.id}", link: admin_link, action: "create in Triage",
        changes: [ *new_values, Change.new("portal user", "citizen", "responsible subject user of #{name}") ])
    else
      checklist_entry(:new, user_email, action: "create in Triage and the portal",
        changes: [ *new_values, Value.new("portal user", "responsible subject user of #{name}") ])
    end
  end

  # the attributes of the existing organization that differ from those of a new one, the activation sets them
  def organization_update
    return {} unless triage_organization

    ZammadApiClient::ORGANIZATION_ATTRIBUTES.reject { |attribute, value| triage_organization.public_send(attribute) == value }
  end

  def organization_changes
    organization_update.map { |attribute, value| Change.new(ORGANIZATION_ATTRIBUTE_NAMES.fetch(attribute), triage_organization.public_send(attribute), value) }
  end

  # its members who are not among the users, to take out of it by hand in Triage (ResponsibleSubjects::Checklist::Fix)
  def organization_fixes
    return [] unless triage_organization

    organization_members.reject { |member| user_emails.any? { _1.casecmp?(member.email.to_s) } }.map do |member|
      Fix.new("organization #{name} (#{triage_organization.id})", triage_link(:organizations, triage_organization.id),
        Step.new("take #{member.email || member.login} (#{member.id}) out of it, or add them to USERS"))
    end
  end

  def organization_members
    @organization_members ||= Array(triage_organization&.member_ids).filter_map { @client.find_user(_1) }
  end

  # a portal user of the responsible subject the activation reuses (MunicipalitySetup)
  def reused_responsible_subject_user?(portal_user)
    portal_user.is_a?(User::ResponsibleSubject) && respond_to?(:existing_responsible_subject, true) &&
      existing_responsible_subject.present? && portal_user.responsible_subject == existing_responsible_subject
  end

  def organization_member?(triage_user)
    organization_members.any? { _1.id == triage_user.id }
  end

  # { email => Triage user } of the USERS that are members of the existing organization
  def organization_members_among_users
    triage_users.select { |_email, user| user && organization_member?(user) }
  end

  def triage_organization
    @triage_organization = @client.find_organization_by_name(name) if !defined?(@triage_organization) && name.present?
    @triage_organization
  end

  # { email => Triage user or nil }
  def triage_users
    @triage_users ||= user_emails.index_with { @client.find_user_by_email(_1) }
  end

  def parse_user_emails(user_emails)
    Array(user_emails).flat_map { _1.to_s.split(",") }.map(&:strip).compact_blank
  end

  def user_emails_errors
    errors = []
    errors << "USERS is missing" if user_emails.empty?
    user_emails.reject { |address| address.match?(URI::MailTo::EMAIL_REGEXP) }.each do |address|
      errors << "#{address} is not a valid email address"
    end
    errors << "USERS contains duplicate emails" if user_emails.map(&:downcase).uniq.size < user_emails.size
    errors
  end

  def organization_role_errors
    [ CUSTOMER_ROLE, EXTERNAL_RESPONSIBLE_SUBJECT_ROLE ].reject { @client.find_role_by_name(_1) }.map { "Triage role #{_1} does not exist" }
  end

  # creates the organization, or reuses the existing one (organization_id), and its users, a Triage user found by email
  # (e.g. left by ProUpgrade, or a member of the existing organization) joins it instead, keeping its other roles
  def create_organization_with_users!(organization_id: nil, existing_users: {})
    if organization_id && organization_update.any?
      @client.update_organization!(organization_id, organization_update)
      @log.call("Triage: existing organization #{organization_id} reused, #{organization_changes.join(", ")}")
    elsif organization_id
      @log.call("Triage: existing organization #{organization_id} reused")
    else
      organization_id = @client.create_organization!(name)
      @log.call("Triage: organization #{organization_id}")
    end

    user_emails.each do |user_email|
      roles = roles_for(user_email)
      if (user = existing_users[user_email])
        roles = (Array(user.roles) - [ CUSTOMER_ROLE, EXTERNAL_RESPONSIBLE_SUBJECT_ROLE ]) + roles
        @client.update_user!(user.id, organization_id: organization_id, roles: roles)
        user_id = user.id
      else
        user_id = @client.create_user!(email: user_email, organization: name, roles: roles, **names_from_email(user_email))
      end
      # perform, not perform_now: its retry would enqueue the job with the client, which can't be serialized
      Triage::UpdatePortalUserFromTriageJob.new.perform(user_id, triage_zammad_client: @client)
      @log.call("Triage and portal: user #{user_email} (#{user_id}), #{roles.join(", ")}#{" (existing)" if user}")
    end
  end
end
