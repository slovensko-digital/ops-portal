# Removes the Triage organization of a municipality that becomes PRO (ProUpgrade, and ProActivation of a municipality
# activated BASIC before): a PRO municipality works its tickets in the Backoffice and has no organization. Its users are
# taken out of it, the role Externý zodpovedný subjekt becomes Customer, so Triage stops emailing them about the
# municipality's tickets. The users themselves stay in Triage and in the portal, where
# Triage::UpdatePortalUserFromTriageJob makes them citizens. Then the organization is deleted, or deactivated when
# Triage refuses to delete it (e.g. tickets still belong to it), the Triage UI can't delete organizations either.
#
# Expects name, @client and @log.
module ResponsibleSubjects::OrganizationRemoval
  CUSTOMER_ROLE = ResponsibleSubjects::OrganizationSetup::CUSTOMER_ROLE
  EXTERNAL_RESPONSIBLE_SUBJECT_ROLE = ResponsibleSubjects::OrganizationSetup::EXTERNAL_RESPONSIBLE_SUBJECT_ROLE

  private

  # the Triage users of the organization
  def fetch_organization_users(organization)
    Array(@client.get_organization(organization.id)["member_ids"]).filter_map { @client.find_user(_1) }
  end

  def remove_organization!(organization, users)
    users.each do |user|
      roles = roles_out_of_organization(user)
      @client.update_user!(user.id, organization_id: nil, roles: roles)
      # Triage sends the same as its user.updated webhook, which does not reach a portal that is down. perform, not
      # perform_now: its retry would enqueue the job with the client, which can't be serialized
      Triage::UpdatePortalUserFromTriageJob.new.perform(user.id, triage_zammad_client: @client)
      @log.call("Triage and portal: #{user_label(user)} taken out of organization #{name}, roles #{roles.join(", ")}")
    end

    delete_or_deactivate_organization!(organization)
  end

  def delete_or_deactivate_organization!(organization)
    @client.delete_organization!(organization.id)
    @log.call("Triage: organization #{name} (#{organization.id}) deleted")
  rescue RuntimeError => e
    @client.update_organization!(organization.id, active: false)
    @log.call("Triage: organization #{name} (#{organization.id}) not deleted, deactivated: #{e.message}")
  end

  def roles_out_of_organization(user)
    Array(user.roles).map { _1 == EXTERNAL_RESPONSIBLE_SUBJECT_ROLE ? CUSTOMER_ROLE : _1 }.uniq
  end

  def user_label(user)
    [ user.email.presence || user.login, "(#{user.id}, #{Array(user.roles).join(", ")})" ].join(" ")
  end

  def external_responsible_subject?(user)
    Array(user.roles).include?(EXTERNAL_RESPONSIBLE_SUBJECT_ROLE)
  end
end
