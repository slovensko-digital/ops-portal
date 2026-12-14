# Prepares an archived municipality for importing its issues into Triage (Triage::ArchivedIssuesImport), before
# BasicActivation or ProActivation, the same for both:
#   - portal: the municipality's responsible subject, reused or created inactive (see ResponsibleSubjects::MunicipalitySetup),
#   - Triage: the responsible subject user, the group of the agent without an email address, so nothing is sent from
#     it before the activation, and the 700 trigger assigning the municipality's tickets to the agent. The import makes
#     the trigger's agent the owner of every imported ticket, one owner of the municipality's tickets.
# It activates nothing. The activation reuses all of it as it reuses what an earlier activation left in Triage
# (ResponsibleSubjects::TriageSetup), sets the group's email address and activates the municipality. Run again, it
# changes only what differs, e.g. an email address set on the group meanwhile.
class ResponsibleSubjects::PreActivation
  include ResponsibleSubjects::MunicipalitySetup
  include ResponsibleSubjects::TriageSetup

  class Invalid < StandardError; end

  attr_reader :triage_agent_email

  def initialize(municipality_id:, triage_agent_email:, client:, log: ->(_message) { })
    @municipality_id = municipality_id.to_s.strip
    @triage_agent_email = triage_agent_email.to_s.strip
    @client = client
    @log = log
  end

  def validate!
    raise Invalid, problems.join("\n") if problems.any?
  end

  def problems
    @problems ||= portal_errors + agent_errors + new_triage_setup_errors
  end

  # the lines of the checklist, see ResponsibleSubjects::Checklist
  def plan
    render_checklist(checklist_title, checklist_sections, problems:, fixes: triage_fixes)
  end

  # the municipality's other active 700 triggers, to resolve by hand, see ResponsibleSubjects::TriageSetup
  def triage_fixes
    return [] if name.blank?

    triage_setup_fixes
  end

  def call
    validate!

    responsible_subject = existing_responsible_subject || create_inactive_responsible_subject!
    create_triage_responsible_subject!(responsible_subject)
    group_id = reuse_or_create_group!
    reuse_or_create_trigger!(group_id, responsible_subject)

    responsible_subject
  end

  private

  def group_email_address_id
    nil
  end

  def checklist_sections
    {
      "Portal" => [
        municipality_heading(activate: false),
        city_parts_heading(activate: false),
        responsible_subject_heading({}, activate: false)
      ],
      "Triage" => municipality ? triage_headings(existing_responsible_subject) : []
    }
  end

  # those of the activation, without its issues: the import comes after this
  def portal_errors
    errors = if municipality
      municipality_record_errors + responsible_subject_record_errors + other_responsible_subjects_named_name_errors
    else
      [ missing_municipality_error ]
    end
    errors << "Responsible subject type #{RESPONSIBLE_SUBJECT_TYPE} does not exist" unless responsible_subjects_type
    errors
  end

  def create_inactive_responsible_subject!
    responsible_subject = ResponsibleSubject.create!(subject_name: name, municipality: municipality,
      responsible_subjects_type: responsible_subjects_type, pro: false, active: false)
    @log.call("Portal: responsible subject #{responsible_subject.id}, inactive")
    responsible_subject
  end
end
