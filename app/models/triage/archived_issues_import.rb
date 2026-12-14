# Imports the issues of an archived municipality into Triage while the portal, Triage and the Backoffices keep running:
# each request of the import is in import mode on its own (ZammadApiClient import:, Ops::ImportRequest in
# ops-triage-zammad), the rest of Triage runs its triggers, notifications and emails as usual.
#
# Expects responsible_subjects:pre_activate (ResponsibleSubjects::PreActivation) before it: the municipality's group,
# without an email address so nothing is sent from it, and its one active 700 trigger. The trigger's agent owns every
# imported ticket, as it owns the municipality's new ones.
#
# The issues are those the activation asks to import (created since MunicipalitySetup::TRIAGE_IMPORT_FROM, not in
# Triage), SyncIssueToTriageJob takes each out of the archive (its archived_state) and creates its ticket in the
# municipality's group, also for its city parts. The municipality stays archived and inactive, so its issues stay
# hidden on the portal until responsible_subjects:activate_basic or activate_pro activates it with IMPORTED=1.
class Triage::ArchivedIssuesImport
  include ResponsibleSubjects::TriageSetup

  class Invalid < StandardError; end

  # after the jobs of the portal's own traffic (ApplicationJob's default 0, smaller runs first): thousands of imported
  # issues ahead of a new one would hold it back from Triage for as long as the import runs
  PRIORITY = 100

  attr_reader :municipality

  # client: an admin's (TRIAGE_ZAMMAD_ADMIN_API_TOKEN), it reads the triggers
  def initialize(municipality:, client:, sync_issue_job: SyncIssueToTriageJob)
    @municipality = municipality
    @client = client
    @sync_issue_job = sync_issue_job
  end

  def name
    municipality.name
  end

  # the trigger's, not an agent's of the task
  def triage_agent_email
    nil
  end

  def issues
    Issue.where(municipality: municipality).to_import_into_triage
  end

  # oldest first, so their tickets get Triage ids roughly in the order the issues were reported. limit: only that many,
  # e.g. to try the import on production first, the oldest of each original state in turn so a few cover them all.
  # Another run imports the rest
  def issues_to_import(limit: nil)
    return issues.order(:created_at, :id).to_a if limit.nil?

    ranked = issues.select("issues.*, ROW_NUMBER() OVER (PARTITION BY #{Issue::ORIGINAL_STATE_ID_SQL} ORDER BY issues.created_at, issues.id) AS state_rank")
    Issue.from(ranked, :issues).order(Arel.sql("state_rank, #{Issue::ORIGINAL_STATE_ID_SQL}")).limit(limit).sort_by { [ _1.created_at, _1.id ] }
  end

  def group
    triage_group
  end

  # the Triage user id of the agent the municipality's active 700 trigger assigns its tickets to
  def owner_id
    active_triggers.first&.dig("perform", "ticket.owner_id", "value") if active_triggers.one?
  end

  def validate!
    raise Invalid, errors.join("\n") if errors.any?
  end

  def errors
    @errors ||= begin
      errors = []
      errors << "#{name} (#{municipality.id}) is active, its issues go to Triage as usual" if municipality.active?
      errors << "#{name} has no issues to import" if issues.none?
      errors.concat(pre_activation_errors)
      errors
    end
  end

  # the imported issues, their jobs are enqueued
  def run!(limit: nil)
    validate!

    issues_to_import(limit:).each { |issue| @sync_issue_job.set(priority: PRIORITY).perform_later(issue, import: true, owner_id: owner_id) }
  end

  private

  def pre_activation_errors
    pre_activate = "run responsible_subjects:pre_activate MUNICIPALITY_ID=#{municipality.id} first"
    return [ "Triage has no group #{name}, #{pre_activate}" ] unless group

    errors = []
    errors << "Triage group #{name} sends emails from email address id #{group.email_address_id}, #{pre_activate}" if group.email_address_id
    if active_triggers.empty?
      errors << "Triage has no active 700 trigger for #{name}, #{pre_activate}"
    elsif active_triggers.many?
      errors << "Triage has #{active_triggers.size} active 700 triggers for #{name} " \
                "(#{active_triggers.map { "#{_1["name"]} (#{_1["id"]})" }.join(", ")}), one owner of the municipality's tickets: deactivate all but one"
    elsif owner_id.nil?
      errors << "The 700 trigger #{active_triggers.first["name"]} (#{active_triggers.first["id"]}) sets no owner, #{pre_activate}"
    end
    errors
  end

  def active_triggers
    @active_triggers ||= triggers_for_municipality.select { _1["active"] }
  end
end
