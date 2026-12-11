# The portal setup of a municipality shared by BasicActivation and ProActivation: the municipality at its boundary in
# its district (kraj) and its responsible subject, both inactive until the Triage setup is done.
#
# The municipality named NAME (case-insensitive) in DISTRICT is reused when it exists and is not active (on production the archived
# ones, locally the ones the dev seeds leave inactive), with its responsible subject when it has one, whatever is
# missing is created. DISTRICT is required, names repeat across Slovakia. BOUNDARY_ID defaults to the existing
# municipality's own. Its responsible subject is
# the one of type Mesto; others of the municipality (Iný subjekt, e.g. its city police) are left as they are. It has to
# be named NAME too: Triage finds the organization and its users by the responsible subject's name, and the group and
# the 700 trigger by the municipality's. A municipality with city parts (Banská Bystrica, Trenčín) is supported when its
# responsible subject covers them all: the activation activates them with it and the 700 trigger matches their tickets
# too. One whose city parts have their own responsible subjects (Bratislava, Košice) is not.
#
# portal_headings list the municipality, those of the same name in other districts, the boundary, the responsible
# subjects and the issues, existing or new, with what the activation changes (see ResponsibleSubjects::Checklist), the
# rake tasks show them and ask to confirm reusing an existing municipality. It counts the existing municipality's issues that are not in Triage by their original state:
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
  # an archived issue's original state is its archived_state
  ORIGINAL_STATE_JOIN = <<~SQL.squish
    JOIN issues_states original_states ON original_states.id = CASE
      WHEN issues.state_id = (SELECT id FROM issues_states WHERE key = 'archived')
      THEN COALESCE(issues.archived_state_id, issues.state_id)
      ELSE issues.state_id
    END
  SQL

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

  # the city parts of the existing municipality, covered by its responsible subject, a new municipality has none
  def city_parts
    @city_parts ||= existing_municipality ? existing_municipality.municipality_districts.alphabetical.to_a : []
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

  def checklist_title
    "#{name.presence || "NAME missing"}, #{district&.name || district_name.presence || "DISTRICT missing"}"
  end

  # the portal records, see ResponsibleSubjects::Checklist. responsible_subject_attributes: what the activation sets on
  # the responsible subject, e.g. { email: "starosta@nizna.sk", pro: false }
  def portal_headings(responsible_subject_attributes)
    [
      municipality_heading,
      city_parts_heading,
      other_municipalities_heading,
      boundary_heading,
      responsible_subject_heading(responsible_subject_attributes),
      issues_heading
    ]
  end

  def municipality_heading
    entries = if name.blank? || district.nil?
      [ checklist_entry(:stop, checklist_title, action: [ ("NAME is missing" if name.blank?), *district_errors ].compact) ]
    elsif existing_municipalities.many?
      existing_municipalities.map do
        checklist_entry(:stop, describe_municipality(_1), action: "several are named #{name} in #{district.name}, this task cannot tell them apart")
      end
    elsif existing_municipality
      errors = municipality_record_errors
      checklist_entry(errors.any? ? :stop : :ok, describe_municipality(existing_municipality), action: errors.presence || "reuse",
        changes: attribute_changes(existing_municipality, active: true, archived: false))
    else
      checklist_entry(:new, action: "create", changes: [
        Value.new("name", name),
        Value.new("district", district.name),
        Value.new("location", "a point inside boundary #{boundary&.id}"),
        Value.new("active", true)
      ])
    end
    checklist_heading("municipality", entries, plural: "municipalities named #{name} in #{district&.name}")
  end

  # the city parts the responsible subject covers, activated with the municipality, the 700 trigger matches their tickets
  def city_parts_heading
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
          changes: attribute_changes(city_part, active: true, archived: false))
      end
    end)
  end

  # those named NAME in other districts, without DISTRICT all of them to pick it from
  def other_municipalities_heading
    if district
      checklist_heading("named #{name} in another district", municipalities_in_other_districts.map do
        checklist_entry(:left, describe_municipality(_1, district: true), action: "left as it is")
      end, plural: "named #{name} in other districts")
    elsif name.present?
      checklist_heading("named #{name}", municipalities_named_name.order(:id).map do
        checklist_entry(:left, describe_municipality(_1, district: true), action: "pass DISTRICT=#{_1.district&.name.inspect} to activate it")
      end)
    end
  end

  def boundary_heading
    if boundary.nil?
      return checklist_heading("boundary", checklist_entry(:stop, @boundary_id.presence&.to_s, action: boundary_errors))
    end

    linked = boundary.municipality
    others = municipalities_located_in_boundary
    description = [
      boundary.id,
      ("a #{boundary.boundary_kind} boundary" if boundary.boundary_kind != "municipality"),
      *others.map { "contains the location of #{_1.name} (#{_1.id}), #{_1.district&.name || "no district"}" }
    ].compact.join(", ")
    errors = boundary_errors
    status, action = if errors.any?
      [ :stop, errors ]
    elsif linked
      [ :ok, "keep, already linked to #{linked.name} (#{linked.id})" ]
    elsif others.any?
      [ :fix, "link to #{name}, check it is the boundary of #{name}, not of the municipality it contains" ]
    else
      [ :ok, "link to #{name}" ]
    end
    changes = if errors.empty? && linked.nil?
      [ Change.new("municipality", nil, existing_municipality ? "#{name} (#{existing_municipality.id})" : "the new #{name}") ]
    else
      []
    end
    checklist_heading("boundary", checklist_entry(status, description, link: portal_link(:admin_municipality_boundaries_url, boundary: boundary.id),
      action:, changes:))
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

  def responsible_subject_heading(attributes)
    entries = if existing_responsible_subjects.many?
      existing_responsible_subjects.map do
        checklist_entry(:stop, describe_responsible_subject(_1), action: "several of type #{RESPONSIBLE_SUBJECT_TYPE}, this task activates only one")
      end
    elsif (responsible_subject = existing_responsible_subject)
      errors = responsible_subject_record_errors
      changes = attribute_changes(responsible_subject, **attributes, active: true)
      if responsible_subject.external_id.blank?
        changes << Change.new("external_id", nil, "the new Triage user")
      end
      [ checklist_entry(errors.any? ? :stop : :ok, describe_responsible_subject(responsible_subject), action: errors.presence || "reuse", changes:) ]
    elsif name.present?
      [ checklist_entry(:new, action: "create", changes: [
        Value.new("subject_name", name),
        Value.new("type", RESPONSIBLE_SUBJECT_TYPE),
        *attributes.map { |attribute, value| Value.new(attribute.to_s, value) },
        Value.new("external_id", "the new Triage user"),
        Value.new("active", true)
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
    return unless existing_municipality

    import = if @issues_imported
      [ :ok, "imported into Triage (IMPORTED=1)" ]
    else
      [ :stop, "import them into Triage first (import_mode), then pass IMPORTED=1" ]
    end
    checklist_heading("issues not in Triage", [
      issues_entry(issues_to_import, "created since #{TRIAGE_IMPORT_FROM.year}", *import, links: !@issues_imported),
      issues_entry(issues_not_in_triage.where(created_at: ...TRIAGE_IMPORT_FROM.in_time_zone), "created before #{TRIAGE_IMPORT_FROM.year}",
        :left, "stay only in the portal"),
      issues_entry(issues_not_in_triage.where.not(state: Issues::State.find_by(key: "archived")), "in another state than Archivovaný",
        :fix, "check them, they are public and open to comments and changes once the municipality is active", links: true)
    ], plural: "issues not in Triage")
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

  # its responsible subjects of other types, which the activation doesn't touch, those of its city parts stop it
  def other_responsible_subjects
    return [] unless existing_municipality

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
    errors + district_errors
  end

  def district_errors
    if district_name.blank?
      [ "DISTRICT is missing, use one of: #{District.order(:name).pluck(:name).join(", ")}" ]
    elsif district.nil?
      [ "District #{district_name.inspect} does not exist, use one of: #{District.order(:name).pluck(:name).join(", ")}" ]
    else
      []
    end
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
    if city_part_responsible_subjects.any?
      errors << "Municipality #{name} (#{existing_municipality.id}) has city parts with their own responsible subjects " \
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
    other_responsible_subjects_named_name.map { other_responsible_subject_named_name_error(_1) }
  end

  def other_responsible_subject_named_name_error(responsible_subject)
    if existing_municipality && responsible_subject.municipality_id == existing_municipality.id && responsible_subject.municipality_district_id.nil?
      "Responsible subject #{name} (#{responsible_subject.id}) of municipality #{name} is of type " \
        "#{responsible_subject.responsible_subjects_type&.name.inspect}, only #{RESPONSIBLE_SUBJECT_TYPE} is supported"
    elsif existing_municipality
      "Responsible subject #{name} (#{responsible_subject.id}) already exists, it is not the one of municipality #{name} (#{existing_municipality.id})"
    else
      "Responsible subject #{responsible_subject.subject_name} already exists"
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

  # "Zázrivá (7), archived, 11 issues", district: with its district
  def describe_municipality(municipality, district: false)
    [
      "#{municipality.name} (#{municipality.id})",
      (municipality.district&.name || "no district" if district),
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

  # an archived municipality is not archived any more, nor are its city parts
  def activate_portal_records!(municipality, responsible_subject)
    municipality.update!(active: true, archived: false)
    municipality.municipality_districts.update_all(active: true, archived: false, updated_at: Time.current)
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
