# The portal setup of a municipality shared by BasicActivation and ProActivation: the municipality at its boundary in
# its district (kraj) and its responsible subject, both inactive until the Triage setup is done.
#
# The municipality named NAME (case-insensitive) in DISTRICT is reused when it exists and is not active (on production the archived
# ones, locally the ones the dev seeds leave inactive), with its responsible subject when it has one, whatever is
# missing is created. DISTRICT is required, names repeat across Slovakia. BOUNDARY_ID defaults to the existing
# municipality's own. Its responsible subject is
# the one of type Mesto, only municipalities without city parts are supported; others of the municipality (Iný subjekt,
# e.g. its city police) are left as they are. It has to be named NAME too: Triage finds the organization and its users
# by the responsible subject's name, and the group and the 700 trigger by the municipality's.
#
# portal_checklist lists the municipality, those of the same name in other districts, the boundary and the responsible
# subjects, existing or new (see ResponsibleSubjects::Checklist), the rake tasks show it and ask to confirm reusing an
# existing municipality. It counts the existing municipality's issues that are not in Triage by their original state:
# an archived municipality's issues are in state Archivovaný, the one they had is archived_state. Those created since
# TRIAGE_IMPORT_FROM have to be imported into Triage (import_mode) first, this task doesn't import them and refuses to
# go on until @issues_imported (IMPORTED=1) says they are, older ones stay only in the portal. Issues in another state than Archivovaný are hidden only while the municipality is archived or its
# responsible subject inactive (see Issue#archived?), the activation makes them public and open to comments and changes.
#
# Expects name, district_name, @boundary_id and @issues_imported.
module ResponsibleSubjects::MunicipalitySetup
  include ResponsibleSubjects::Checklist

  RESPONSIBLE_SUBJECT_TYPE = "Mesto"
  # issues created since then are imported into Triage when their municipality is activated
  TRIAGE_IMPORT_FROM = Date.new(2020, 1, 1)

  def boundary
    @boundary ||= if @boundary_id.present?
      MunicipalityBoundary.find_by(id: @boundary_id)
    else
      existing_boundary
    end
  end

  def district
    @district ||= District.where("lower(name) = lower(?)", district_name).first if district_name.present?
  end

  # the municipality named NAME in DISTRICT, nil when there is none or more than one
  def existing_municipality
    existing_municipalities.first if existing_municipalities.one?
  end

  # the Mesto responsible subject of the existing municipality as a whole (not of a city part), nil when there is none
  # or more than one
  def existing_responsible_subject
    existing_responsible_subjects.first if existing_responsible_subjects.one?
  end

  # municipalities named NAME in other districts (kraje) than DISTRICT, which the activation doesn't touch
  def municipalities_in_other_districts
    @municipalities_in_other_districts ||= if name.blank? || district.nil?
      []
    else
      municipalities_named_name.where.not(id: existing_municipalities.map(&:id)).order(:id).to_a
    end
  end

  private

  # responsible_subject_changes: what is set on the responsible subject, e.g. "email starosta@nizna.sk, BASIC"
  def portal_checklist(responsible_subject_changes)
    [
      "Portal",
      *municipality_checklist,
      boundary_checklist,
      *responsible_subject_checklist(responsible_subject_changes),
      *issues_checklist
    ]
  end

  def municipality_checklist
    lines = if name.blank? || district.nil?
      [ checklist_line("municipality", "?", [ name.presence || "NAME missing", district_name.presence || "DISTRICT missing" ].join(", "), PROBLEM) ]
    elsif existing_municipalities.many?
      existing_municipalities.map { checklist_line("municipality", "exists", describe_municipality(_1), "✗ several named #{name} in #{district.name}") }
    elsif existing_municipality
      action = if municipality_record_errors.any?
        PROBLEM
      else
        "reuse, activated#{" and no longer archived" if existing_municipality.archived?} at the end"
      end
      [ checklist_line("municipality", "exists", describe_municipality(existing_municipality), action) ]
    else
      [ checklist_line("municipality", "new", "#{name}, #{district.name}", "create, activated at the end") ]
    end

    if district
      lines + municipalities_in_other_districts.map { checklist_line("same name, other district", "exists", describe_municipality(_1), "left as it is") }
    elsif name.present?
      # without DISTRICT all of them, to pick the DISTRICT from
      lines + municipalities_named_name.order(:id).map { checklist_line("same name", "exists", describe_municipality(_1), "pass its DISTRICT to activate it") }
    else
      lines
    end
  end

  def boundary_checklist
    return checklist_line("boundary", "missing", @boundary_id.presence || "BOUNDARY_ID not given", PROBLEM) if boundary.nil?

    linked = boundary.municipality
    others = municipalities_located_in_boundary
    description = [
      boundary.id,
      ("a #{boundary.boundary_kind} boundary" if boundary.boundary_kind != "municipality"),
      linked ? "linked to #{linked.name} (#{linked.id}), #{linked.district&.name || "no district"}" : "not linked to any municipality",
      *others.map { "contains the location of #{_1.name} (#{_1.id}), #{_1.district&.name || "no district"}" }
    ].compact.join(", ")
    action = if boundary_errors.any?
      linked && linked != existing_municipality ? "✗ belongs to another municipality" : PROBLEM
    elsif linked
      "keep"
    else
      "link to #{name}#{" ⚠ check it is the boundary of #{name}, not of the municipality it contains" if others.any?}"
    end
    checklist_line("boundary", "exists", description, action)
  end

  # municipalities other than the one activated and the one linked to the boundary whose location lies in the
  # boundary, the boundary may be theirs
  def municipalities_located_in_boundary
    Municipality.where.not(id: [ existing_municipality&.id, boundary.municipality_id ].compact)
      .where.not(latitude: nil).where.not(longitude: nil)
      .where(
        "ST_Covers((SELECT boundary FROM municipality_boundaries WHERE id = ?), " \
        "ST_SetSRID(ST_MakePoint(municipalities.longitude, municipalities.latitude), 4326))", boundary.id
      )
      .order(:id).to_a
  end

  def responsible_subject_checklist(changes)
    lines = if existing_responsible_subjects.many?
      existing_responsible_subjects.map do
        checklist_line("responsible subject", "exists", describe_responsible_subject(_1), "✗ several of type #{RESPONSIBLE_SUBJECT_TYPE}")
      end
    elsif existing_responsible_subject
      action = responsible_subject_record_errors.any? ? PROBLEM : "reuse, #{changes}, activated at the end"
      [ checklist_line("responsible subject", "exists", describe_responsible_subject(existing_responsible_subject), action) ]
    else
      [ checklist_line("responsible subject", "new", "#{name}, #{RESPONSIBLE_SUBJECT_TYPE}", "create, #{changes}, activated at the end") ]
    end

    lines += other_responsible_subjects_named_name.map do
      checklist_line("responsible subject", "exists", describe_responsible_subject(_1), "✗ another one named #{name}")
    end
    lines + (other_responsible_subjects - other_responsible_subjects_named_name).map do
      checklist_line("other responsible subject", "exists", describe_responsible_subject(_1), "left as it is")
    end
  end

  # the issues of the municipality and its responsible subject that are not in Triage
  def issues_checklist
    return [] unless existing_municipality

    not_archived = issues_not_in_triage.where.not(state: Issues::State.find_by(key: "archived"))
    [
      issues_line("issues to import", issues_to_import, "created since #{TRIAGE_IMPORT_FROM}",
        @issues_imported ? "imported into Triage (IMPORTED=1)" : "✗ import them into Triage (import_mode) first, then pass IMPORTED=1"),
      issues_line("issues before #{TRIAGE_IMPORT_FROM.year}", issues_not_in_triage.where(created_at: ...TRIAGE_IMPORT_FROM.in_time_zone),
        "created before #{TRIAGE_IMPORT_FROM}", "not imported, stay only in the portal"),
      issues_line("issues not archived", not_archived, "in another state than Archivovaný",
        "⚠ public and open to comments and changes once it is active")
    ].compact
  end

  # "3 created since 2020-01-01, not in Triage, original states Vyriešený 2, Čakajúci 1", nil when there are none
  def issues_line(record, issues, which, action)
    by_state = issues.joins("JOIN issues_states original_states ON original_states.id = #{original_state_id_sql}").group("original_states.name").count
    return if by_state.empty?

    states = by_state.sort_by { |state, count| [ -count, state ] }.map { |state, count| "#{state} #{count}" }
    checklist_line(record, "exists", "#{by_state.values.sum} #{which}, not in Triage, original states #{states.join(", ")}", action)
  end

  # an archived issue's original state is its archived_state
  def original_state_id_sql
    archived_id = Issues::State.find_by(key: "archived")&.id.to_i
    "CASE WHEN issues.state_id = #{archived_id} THEN COALESCE(issues.archived_state_id, issues.state_id) ELSE issues.state_id END"
  end

  def existing_municipalities
    @existing_municipalities ||= if name.blank? || district.nil?
      []
    else
      municipalities_named_name.where(district: district).order(:id).to_a
    end
  end

  # whatever the case, "nižná" finds Nižná
  def municipalities_named_name
    Municipality.where("lower(name) = lower(?)", name)
  end

  def responsible_subjects_named_name
    ResponsibleSubject.where("lower(subject_name) = lower(?)", name)
  end

  def existing_responsible_subjects
    @existing_responsible_subjects ||= if existing_municipality
      municipality_responsible_subjects.where(responsible_subjects_type: responsible_subjects_type).order(:id).to_a
    else
      []
    end
  end

  # its responsible subjects of other types or of its city parts, which the activation doesn't touch
  def other_responsible_subjects
    return [] unless existing_municipality

    municipality_responsible_subjects.where.not(id: existing_responsible_subjects.map(&:id)).order(:id).to_a
  end

  # responsible subjects named NAME other than the one activated, Triage would not tell them apart
  def other_responsible_subjects_named_name
    return [] if name.blank?

    @other_responsible_subjects_named_name ||= responsible_subjects_named_name.where.not(id: existing_responsible_subjects.map(&:id)).order(:id).to_a
  end

  def municipality_responsible_subjects
    ResponsibleSubject.where(municipality: existing_municipality)
  end

  def existing_boundary
    MunicipalityBoundary.municipalities.find_by(municipality: existing_municipality) if existing_municipality
  end

  def municipality_errors
    errors = []
    errors << "NAME is missing" if name.blank?
    errors.concat(boundary_errors)

    if existing_municipalities.many?
      errors << "Several municipalities are named #{name} in #{district.name}: " \
                "#{existing_municipalities.map { describe_municipality(_1) }.join("; ")}, this task cannot tell them apart"
    elsif existing_municipality
      errors.concat(existing_municipality_errors)
    elsif name.present? && responsible_subjects_named_name.exists?
      errors << "Responsible subject #{name} already exists"
    end

    errors << "Responsible subject type #{RESPONSIBLE_SUBJECT_TYPE} does not exist" unless responsible_subjects_type
    if district_name.blank?
      errors << "DISTRICT is missing, use one of: #{District.order(:name).pluck(:name).join(", ")}"
    elsif district.nil?
      errors << "District #{district_name.inspect} does not exist, use one of: #{District.order(:name).pluck(:name).join(", ")}"
    end

    errors
  end

  def boundary_errors
    if boundary.nil? && @boundary_id.blank?
      existing_municipality ? [ "Municipality #{name} has no boundary, pass BOUNDARY_ID" ] : [ "BOUNDARY_ID is missing" ]
    elsif boundary.nil?
      [ "Municipality boundary #{@boundary_id.inspect} does not exist, find it in /admin/municipality_boundaries" ]
    elsif boundary.boundary_kind != "municipality"
      [ "Municipality boundary #{boundary.id} is a #{boundary.boundary_kind}, only municipality boundaries are supported" ]
    elsif boundary.municipality.present? && boundary.municipality != existing_municipality
      [ "Municipality boundary #{boundary.id} already belongs to municipality #{boundary.municipality.name} (#{boundary.municipality_id})" ]
    elsif existing_boundary && existing_boundary != boundary
      [ "Municipality #{name} already has boundary #{existing_boundary.id}, not #{boundary.id}" ]
    else
      []
    end
  end

  def existing_municipality_errors
    municipality_record_errors + responsible_subject_record_errors + other_responsible_subjects_named_name_errors + issues_to_import_errors
  end

  def municipality_record_errors
    errors = []
    if existing_municipality.name != name
      errors << "Municipality #{existing_municipality.name} (#{existing_municipality.id}) is named differently than " \
                "#{name.inspect}, pass NAME=#{existing_municipality.name.inspect}, Triage gets its exact name"
    end
    errors << "Municipality #{name} (#{existing_municipality.id}) is already active" if existing_municipality.active?
    if existing_municipality.has_municipality_districts?
      errors << "Municipality #{name} (#{existing_municipality.id}) has city parts, which this task does not support"
    end
    errors
  end

  def responsible_subject_record_errors
    errors = []
    if existing_responsible_subjects.many?
      errors << "Municipality #{name} has several #{RESPONSIBLE_SUBJECT_TYPE} responsible subjects: " \
                "#{existing_responsible_subjects.map { describe_responsible_subject(_1) }.join("; ")}, this task activates only one"
    elsif (responsible_subject = existing_responsible_subject)
      if responsible_subject.subject_name != name
        errors << "Responsible subject #{responsible_subject.subject_name.inspect} (#{responsible_subject.id}) of municipality " \
                  "#{name} is not named #{name}. Triage finds the organization and its users by the responsible subject's " \
                  "name and the group and the 700 trigger by the municipality's, this task needs them to be the same"
      end
      errors << "Responsible subject #{responsible_subject.subject_name} is already active" if responsible_subject.active?
      if responsible_subject.external_id.present?
        errors << "Responsible subject #{responsible_subject.subject_name} already has Triage user #{responsible_subject.external_id}"
      end
    end

    errors
  end

  def other_responsible_subjects_named_name_errors
    other_responsible_subjects_named_name.map do |responsible_subject|
      if responsible_subject.municipality_id == existing_municipality.id && responsible_subject.municipality_district_id.nil?
        "Responsible subject #{name} (#{responsible_subject.id}) of municipality #{name} is of type " \
          "#{responsible_subject.responsible_subjects_type&.name.inspect}, only #{RESPONSIBLE_SUBJECT_TYPE} is supported"
      else
        "Responsible subject #{name} (#{responsible_subject.id}) already exists, it is not the one of municipality #{name} (#{existing_municipality.id})"
      end
    end
  end

  # those that have to be imported into Triage before the activation
  def issues_to_import
    issues_not_in_triage.where(created_at: TRIAGE_IMPORT_FROM.in_time_zone..)
  end

  def issues_to_import_errors
    return [] if @issues_imported

    count = issues_to_import.count
    return [] if count.zero?

    [ "#{count} issues of municipality #{name} created since #{TRIAGE_IMPORT_FROM} are not in Triage, import them " \
      "(import_mode, restrict public access to Triage and the Backoffices first) and pass IMPORTED=1" ]
  end

  # the existing municipality's and its responsible subject's issues that are not in Triage
  def issues_not_in_triage
    issues = Issue.where(municipality: existing_municipality)
    issues = issues.or(Issue.where(responsible_subject: existing_responsible_subject)) if existing_responsible_subject
    issues.where(triage_external_id: nil, resolution_external_id: nil)
  end

  def describe_municipality(municipality)
    boundaries = MunicipalityBoundary.where(municipality: municipality).pluck(:id)
    [
      "#{municipality.name} (#{municipality.id})",
      municipality.district&.name || "no district",
      municipality.active? ? "active" : "inactive",
      ("archived" if municipality.archived?),
      ("on the old portal" if municipality.active_on_old_portal?),
      ("city parts" if municipality.has_municipality_districts?),
      ("legacy id #{municipality.legacy_id}" if municipality.legacy_id),
      boundaries.any? ? "boundary #{boundaries.join(", ")}" : "no boundary",
      "#{municipality.issues.count} issues",
      "created #{municipality.created_at.to_date}"
    ].compact.join(", ")
  end

  def describe_responsible_subject(responsible_subject)
    users = responsible_subject.portal_users.order(:email).pluck(:email)
    [
      "#{responsible_subject.subject_name} (#{responsible_subject.id})",
      responsible_subject.responsible_subjects_type&.name,
      responsible_subject.active? ? "active" : "inactive",
      responsible_subject.pro? ? "PRO" : "BASIC",
      "email #{responsible_subject.email.presence || "none"}",
      ("Triage user #{responsible_subject.external_id}" if responsible_subject.external_id.present?),
      ("legacy id #{responsible_subject.legacy_id}" if responsible_subject.legacy_id),
      users.any? ? "portal users #{users.join(", ")}" : "no portal users",
      ("#{responsible_subject.clients.active.count} active Clients" if responsible_subject.clients.active.any?),
      "#{responsible_subject.issues.count} issues",
      "created #{responsible_subject.created_at.to_date}"
    ].compact.join(", ")
  end

  # the inactive municipality and responsible subject, existing or created
  def prepare_portal_records(email:, pro:)
    ActiveRecord::Base.transaction do
      municipality = existing_municipality || create_municipality!
      boundary.update!(municipality: municipality)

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

      @log.call("Portal: #{existing_municipality ? "existing" : "new"} municipality #{municipality.id}, " \
        "#{existing_responsible_subject ? "existing" : "new"} responsible subject #{responsible_subject.id}, both inactive")

      [ municipality, responsible_subject ]
    end
  end

  def create_municipality!
    latitude, longitude = point_on_boundary
    Municipality.create!(name: name, district: district, latitude: latitude, longitude: longitude, active: false)
  end

  # an archived municipality is not archived any more
  def activate_portal_records!(municipality, responsible_subject)
    municipality.update!(active: true, archived: false)
    responsible_subject.update!(active: true)
  end

  # a point inside the boundary, unlike its centroid, which lies outside of a C shaped municipality
  def point_on_boundary
    MunicipalityBoundary.where(id: boundary.id)
      .pick(Arel.sql("ST_Y(ST_PointOnSurface(boundary))"), Arel.sql("ST_X(ST_PointOnSurface(boundary))"))
  end

  def responsible_subjects_type
    @responsible_subjects_type ||= ResponsibleSubjects::Type.find_by(name: RESPONSIBLE_SUBJECT_TYPE)
  end
end
