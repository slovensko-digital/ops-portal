# The portal setup of a municipality shared by BasicActivation and ProActivation: the municipality and its responsible
# subject, both inactive until the Triage setup is done.
#
# The municipality MUNICIPALITY_ID (see ResponsibleSubjects::MunicipalityLookup) has to exist and not be active: on
# production the archived ones and those created in the admin (/admin/municipalities/new), locally the ones the dev
# seeds leave inactive. Its boundaries are mapped in the admin too, the activation only warns when it has none: no issue
# can be reported in it until it does (Municipality.find_by_coordinates). Its responsible subject is the one of type
# Mesto, reused when it has one, otherwise created; others of the municipality (Iný subjekt, e.g. its city police) are
# left as they are. A municipality with city parts (Banská Bystrica, Trenčín)
# is supported when its responsible subject covers them all: the activation activates them with it and the 700 trigger
# matches their tickets too. One whose city parts have their own responsible subjects (Bratislava, Košice) is not.
#
# portal_headings list the municipality, the responsible subjects and the issues, existing or new, with what the
# activation changes (see ResponsibleSubjects::Checklist), the rake tasks show them and ask to confirm activating the
# municipality. It counts the municipality's issues that are not in Triage by their original state: an archived
# municipality's issues are in state Archivovaný, the one they had is archived_state. Those created since
# TRIAGE_IMPORT_FROM have to be imported into Triage first (PreActivation, triage:import_archived_issues), this task doesn't import them and refuses to
# go on while any is not in Triage, unless @issues_imported (IMPORTED=1) leaves them only in the portal (the seeded
# municipalities). Older ones stay only in the portal. Issues in another state
# than Archivovaný are hidden only while the municipality is archived or its responsible subject inactive (see
# Issue#archived?), the activation makes them public and open to comments and changes.
#
# Expects @municipality_id and @issues_imported.
module ResponsibleSubjects::MunicipalitySetup
  include ResponsibleSubjects::Checklist
  include ResponsibleSubjects::MunicipalityLookup

  # issues created since then are imported into Triage when their municipality is activated
  TRIAGE_IMPORT_FROM = Date.new(2020, 1, 1)
  # an archived issue's original state is its archived_state
  ORIGINAL_STATE_JOIN = "JOIN issues_states original_states ON original_states.id = #{Issue::ORIGINAL_STATE_ID_SQL}"

  # the city parts of the municipality, covered by its responsible subject
  def city_parts
    @city_parts ||= municipality ? municipality.municipality_districts.alphabetical.to_a : []
  end

  private

  def checklist_title
    if municipality
      "#{name}, #{municipality.district&.name || "no district"}"
    else
      "Municipality #{@municipality_id.to_s.presence || "MUNICIPALITY_ID missing"}"
    end
  end

  # the portal records, see ResponsibleSubjects::Checklist. responsible_subject_attributes: what the activation sets on
  # the responsible subject, e.g. { email: "starosta@nizna.sk", pro: false }
  def portal_headings(responsible_subject_attributes)
    [
      municipality_heading,
      city_parts_heading,
      responsible_subject_heading(responsible_subject_attributes),
      issues_heading,
      subscriptions_heading
    ]
  end

  # activate: false for PreActivation, which leaves them inactive
  def municipality_heading(activate: true)
    entry = if municipality
      errors = municipality_record_errors
      status = if errors.any?
        :stop
      else
        municipality_mapped? ? :ok : :fix
      end
      checklist_entry(status, describe_municipality(municipality), link: portal_link(:admin_municipality_url, municipality),
        action: errors.presence || [ "reuse", *unmapped_municipality_warning ],
        changes: (activate ? attribute_changes(municipality, active: true, archived: false) : []))
    else
      checklist_entry(:stop, @municipality_id.to_s.presence, link: portal_link(:admin_municipalities_url), action: missing_municipality_error)
    end
    checklist_heading("municipality", entry)
  end

  # it has a boundary of its own or one of its city parts', mapped in the admin (MunicipalityBoundary#map_to)
  def municipality_mapped?
    return @municipality_mapped if defined?(@municipality_mapped)

    @municipality_mapped = MunicipalityBoundary.where(municipality: municipality).where(MunicipalityBoundary::MATCHED_SQL).exists?
  end

  # nil when it has a boundary, the activation goes on without one
  def unmapped_municipality_warning
    return if municipality_mapped?

    "it has no boundary, no issue can be reported in it until it is mapped in /admin/municipality_boundaries"
  end

  # the city parts the responsible subject covers, activated with the municipality, the 700 trigger matches their tickets
  def city_parts_heading(activate: true)
    checklist_heading("city part", city_parts.map do |city_part|
      responsible_subjects = city_part_responsible_subjects.select { _1.municipality_district_id == city_part.id }
      description = [
        "#{city_part.name} (#{city_part.id})",
        *responsible_subjects.map { "responsible subject #{describe_responsible_subject(_1)}" }
      ].join(", ")
      if responsible_subjects.any?
        checklist_entry(:stop, description, action: "has its own responsible subject, this task activates only city parts covered by #{name}")
      else
        checklist_entry(:ok, description, action: "covered by #{name}, its tickets (#{name}::#{city_part.name}) go to the 700 trigger",
          changes: (activate ? attribute_changes(city_part, active: true, archived: false) : []))
      end
    end)
  end

  def responsible_subject_heading(attributes, activate: true)
    entries = if existing_responsible_subjects.many?
      existing_responsible_subjects.map do
        checklist_entry(:stop, describe_responsible_subject(_1), action: "several of type #{RESPONSIBLE_SUBJECT_TYPE}, this task activates only one")
      end
    elsif (responsible_subject = existing_responsible_subject)
      errors = responsible_subject_record_errors
      changes = attribute_changes(responsible_subject, activate ? attributes.merge(active: true) : attributes)
      if responsible_subject.external_id.blank?
        changes << Change.new("external_id", nil, "the new Triage user")
      end
      [ checklist_entry(errors.any? ? :stop : :ok, describe_responsible_subject(responsible_subject), action: errors.presence || "reuse", changes:) ]
    elsif municipality
      [ checklist_entry(:new, action: "create", changes: [
        Value.new("subject_name", name),
        Value.new("type", RESPONSIBLE_SUBJECT_TYPE),
        *attributes.map { |attribute, value| Value.new(attribute.to_s, value) },
        Value.new("external_id", "the new Triage user"),
        Value.new("active", activate)
      ]) ]
    else
      []
    end

    entries += other_responsible_subjects_named_name.map do
      checklist_entry(:stop, describe_responsible_subject(_1), action: other_responsible_subject_named_name_error(_1))
    end
    entries += (other_responsible_subjects - other_responsible_subjects_named_name).map do
      checklist_entry(:left, describe_responsible_subject(_1), action: "left as it is")
    end
    checklist_heading("responsible subject", entries)
  end

  # the issues of the municipality and its responsible subject that are not in Triage
  def issues_heading
    return unless municipality

    import = if @issues_imported
      [ :left, "stay only in the portal (IMPORTED=1)" ]
    else
      [ :stop, "import them into Triage first (responsible_subjects:pre_activate, then triage:import_archived_issues)" ]
    end
    checklist_heading("issues not in Triage", [
      issues_entry(issues_to_import, "created since #{TRIAGE_IMPORT_FROM.year}", *import, links: !@issues_imported),
      issues_entry(issues_not_in_triage.where(created_at: ...TRIAGE_IMPORT_FROM.in_time_zone), "created before #{TRIAGE_IMPORT_FROM.year}",
        :left, "stay only in the portal"),
      issues_entry(issues_not_in_triage.where.not(state: Issues::State.find_by(key: "archived")), "in another state than Archivovaný",
        :fix, "check them, they are public and open to comments and changes once the municipality is active", links: true)
    ], plural: "issues not in Triage")
  end

  # the subscriptions of its issues out of the archive, inactive while the municipality was archived: the activation
  # activates them, their subscribers are notified about the issues again
  def subscriptions_heading
    return unless municipality

    count = subscriptions_to_activate.count
    return if count.zero?

    checklist_heading("subscriptions", checklist_entry(:ok, "#{count} inactive, of issues in another state than Archivovaný",
      action: "activate them, their subscribers are notified again", changes: [ Change.new("active", false, true) ]))
  end

  def subscriptions_to_activate
    IssueSubscription.where(active: false, issue: Issue.where(municipality: municipality).where.not(state: Issues::State.archived))
  end

  # "6 created since 2020: Vyriešený 2, Čakajúci 1, …" by their original state, nil when there are none. links: one
  # line with the link of each issue
  def issues_entry(issues, which, status, action, links: false)
    with_original_state = issues.joins(ORIGINAL_STATE_JOIN)
    by_state = with_original_state.group("original_states.name").count
    return if by_state.empty?

    states = by_state.sort_by { |state, count| [ -count, state ] }.map { |state, count| "#{state} #{count}" }
    count = by_state.values.sum
    details = if links
      rows = with_original_state.order(:created_at, :id).limit(ISSUE_LINKS_LIMIT).pluck(:id, "original_states.name", :created_at)
      rows.map { |id, state, created_at| "↗ #{portal_link(:issue_url, id)}  #{state}, #{created_at.year}" } +
        (count > rows.size ? [ "… and #{count - rows.size} more" ] : [])
    else
      []
    end
    checklist_entry(status, "#{count} #{which}: #{states.join(", ")}", action:, details:)
  end

  def responsible_subjects_named_name
    ResponsibleSubject.where("lower(subject_name) = lower(?)", name)
  end

  # its responsible subjects of other types, which the activation doesn't touch, those of its city parts stop it
  def other_responsible_subjects
    return [] unless municipality

    municipality_responsible_subjects.where.not(id: existing_responsible_subjects.map(&:id)).order(:id).to_a - city_part_responsible_subjects
  end

  # the responsible subjects of its city parts (Bratislava's MÚ Staré Mesto), the municipality is not covered by one
  def city_part_responsible_subjects
    @city_part_responsible_subjects ||= if city_parts.any?
      ResponsibleSubject.where(municipality_district: city_parts).order(:id).to_a
    else
      []
    end
  end

  # responsible subjects named NAME other than the one activated, Triage would not tell them apart
  def other_responsible_subjects_named_name
    return [] if name.blank?

    @other_responsible_subjects_named_name ||= responsible_subjects_named_name.where.not(id: existing_responsible_subjects.map(&:id)).order(:id).to_a
  end

  def municipality_errors
    errors = municipality ? existing_municipality_errors : [ missing_municipality_error ]
    errors << "Responsible subject type #{RESPONSIBLE_SUBJECT_TYPE} does not exist" unless responsible_subjects_type
    errors
  end

  def missing_municipality_error
    "#{municipality_lookup_error}, or create it in /admin/municipalities/new"
  end

  def existing_municipality_errors
    municipality_record_errors + responsible_subject_record_errors + other_responsible_subjects_named_name_errors + issues_to_import_errors
  end

  def municipality_record_errors
    errors = []
    errors << "Municipality #{name} (#{municipality.id}) is already active" if municipality.active?
    if city_part_responsible_subjects.any?
      errors << "Municipality #{name} (#{municipality.id}) has city parts with their own responsible subjects " \
                "(#{city_part_responsible_subjects.map(&:subject_name).join(", ")}), this task activates only a municipality " \
                "whose responsible subject covers all its city parts"
    end
    errors
  end

  def responsible_subject_record_errors
    errors = []
    if existing_responsible_subjects.many?
      errors << "Municipality #{name} has several #{RESPONSIBLE_SUBJECT_TYPE} responsible subjects: " \
                "#{existing_responsible_subjects.map { describe_responsible_subject(_1) }.join("; ")}, this task activates only one"
    elsif (responsible_subject = existing_responsible_subject)
      name_error = responsible_subject_name_error(responsible_subject)
      errors << name_error if name_error
      errors << "Responsible subject #{responsible_subject.subject_name} is already active" if responsible_subject.active?
    end

    errors
  end

  def other_responsible_subjects_named_name_errors
    other_responsible_subjects_named_name.map { other_responsible_subject_named_name_error(_1) }
  end

  def other_responsible_subject_named_name_error(responsible_subject)
    if responsible_subject.municipality_id == municipality.id && responsible_subject.municipality_district_id.nil?
      "Responsible subject #{name} (#{responsible_subject.id}) of municipality #{name} is of type " \
        "#{responsible_subject.responsible_subjects_type&.name.inspect}, only #{RESPONSIBLE_SUBJECT_TYPE} is supported"
    else
      "Responsible subject #{name} (#{responsible_subject.id}) already exists, it is not the one of municipality #{name} (#{municipality.id})"
    end
  end

  # those that have to be imported into Triage before the activation
  def issues_to_import
    issues_not_in_triage.to_import_into_triage
  end

  def issues_to_import_errors
    return [] if @issues_imported

    count = issues_to_import.count
    return [] if count.zero?

    [ "#{count} issues of municipality #{name} created since #{TRIAGE_IMPORT_FROM} are not in Triage, import them " \
      "(bin/rails responsible_subjects:pre_activate, then triage:import_archived_issues MUNICIPALITY_ID=#{municipality.id})" ]
  end

  # the municipality's and its responsible subject's issues that are not in Triage
  def issues_not_in_triage
    issues = Issue.where(municipality: municipality)
    issues = issues.or(Issue.where(responsible_subject: existing_responsible_subject)) if existing_responsible_subject
    issues.not_in_triage
  end

  # "Zázrivá (7), archived, 11 issues"
  def describe_municipality(municipality)
    [
      "#{municipality.name} (#{municipality.id})",
      ("active" if municipality.active?),
      ("archived" if municipality.archived?),
      ("on the old portal" if municipality.active_on_old_portal?),
      ("city parts" if municipality.has_municipality_districts?),
      ("legacy id #{municipality.legacy_id}" if municipality.legacy_id),
      "#{municipality.issues.count} issues"
    ].compact.join(", ")
  end

  # "Zázrivá (30), Mesto, BASIC, 10 issues"
  def describe_responsible_subject(responsible_subject)
    users = responsible_subject.portal_users.order(:email).pluck(:email)
    [
      "#{responsible_subject.subject_name} (#{responsible_subject.id})",
      responsible_subject.responsible_subjects_type&.name,
      responsible_subject.pro? ? "PRO" : "BASIC",
      ("active" if responsible_subject.active?),
      ("Triage user #{responsible_subject.external_id}" if responsible_subject.external_id.present?),
      ("legacy id #{responsible_subject.legacy_id}" if responsible_subject.legacy_id),
      ("portal users #{users.join(", ")}" if users.any?),
      ("#{responsible_subject.clients.active.count} active Clients" if responsible_subject.clients.active.any?),
      "#{responsible_subject.issues.count} issues"
    ].compact.join(", ")
  end

  # the inactive responsible subject of the municipality, existing or created
  def prepare_responsible_subject!(email:, pro:)
    responsible_subject = existing_responsible_subject
    if responsible_subject
      responsible_subject.update!(email: email, pro: pro)
    else
      responsible_subject = ResponsibleSubject.create!(
        subject_name: name,
        email: email,
        municipality: municipality,
        responsible_subjects_type: responsible_subjects_type,
        pro: pro,
        active: false
      )
    end

    @log.call("Portal: municipality #{municipality.id}, " \
      "#{existing_responsible_subject ? "existing" : "new"} responsible subject #{responsible_subject.id}, both inactive")

    responsible_subject
  end

  # an archived municipality is not archived any more, nor are its city parts, the subscriptions of its issues are active
  def activate_portal_records!(responsible_subject)
    municipality.update!(active: true, archived: false)
    municipality.municipality_districts.update_all(active: true, archived: false, updated_at: Time.current)
    responsible_subject.update!(active: true)
    subscriptions = subscriptions_to_activate.update_all(active: true, updated_at: Time.current)
    @log.call("Portal: #{subscriptions} subscriptions activated") if subscriptions.positive?
  end
end
