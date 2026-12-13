# Imports the issues of an archived municipality into Triage while the portal, Triage and the Backoffices keep running:
# each request of the import is in import mode on its own (ZammadApiClient import:, Ops::ImportRequest in
# ops-triage-zammad), the rest of Triage runs its triggers, notifications and emails as usual.
#
# The issues are those the activation asks to import (created since MunicipalitySetup::TRIAGE_IMPORT_FROM, not in
# Triage), SyncIssueToTriageJob takes each out of the archive (its archived_state) and creates its ticket in the
# municipality's group, also for its city parts, as its 700 trigger routes them. The municipality stays archived and inactive, so its issues stay hidden on the portal until
# responsible_subjects:activate_basic or activate_pro activates it with IMPORTED=1, which reuses the group.
class Triage::ArchivedIssuesImport
  class Invalid < StandardError; end

  # after the jobs of the portal's own traffic (ApplicationJob's default 0, smaller runs first): thousands of imported
  # issues ahead of a new one would hold it back from Triage for as long as the import runs
  PRIORITY = 100

  attr_reader :municipality

  # setup_client: an admin's, to create the group when there is none (TRIAGE_ZAMMAD_ADMIN_API_TOKEN)
  def initialize(municipality:, client: TriageZammadEnvironment.client, setup_client: nil, sync_issue_job: SyncIssueToTriageJob)
    @municipality = municipality
    @client = client
    @setup_client = setup_client
    @sync_issue_job = sync_issue_job
  end

  def issues
    Issue.where(municipality: municipality, triage_external_id: nil, resolution_external_id: nil)
      .where(created_at: ResponsibleSubjects::MunicipalitySetup::TRIAGE_IMPORT_FROM.in_time_zone..)
  end

  def group
    return @group if defined?(@group)

    @group = @client.find_group_by_name(municipality.name)
  end

  def validate!
    errors = []
    errors << "#{municipality.name} (#{municipality.id}) is active, its issues go to Triage as usual" if municipality.active?
    errors << "#{municipality.name} has no issues to import" if issues.none?
    errors << "Triage has no group #{municipality.name}, TRIAGE_ZAMMAD_ADMIN_API_TOKEN creates it" if !group && @setup_client.nil?
    raise Invalid, errors.join("\n") if errors.any?
  end

  # the imported issues, their jobs are enqueued
  def run!
    validate!
    ensure_group!

    issues.to_a.each { |issue| @sync_issue_job.set(priority: PRIORITY).perform_later(issue, import: true) }
  end

  def ensure_group!
    return group if group

    email_address = @setup_client.find_email_address(ResponsibleSubjects::TriageSetup::GROUP_EMAIL_ADDRESS)
    group_id = @setup_client.create_group!(municipality.name, email_address_id: email_address.fetch("id"))
    @setup_client.add_group_to_role!(ResponsibleSubjects::TriageSetup::PORTAL_TECH_ACCOUNT_ROLE, group_id)
    @group = @client.find_group_by_name(municipality.name)
  end
end
