# The portal setup of a municipality shared by BasicActivation and ProActivation: the municipality at its boundary in
# its district (kraj) and its responsible subject, both inactive until the Triage setup is done.
#
# The municipality named NAME (case-insensitive) in DISTRICT is reused when it exists and is not active (on production the archived
# ones, locally the ones the dev seeds leave inactive), with its responsible subject when it has one, whatever is
# missing is created. BOUNDARY_ID and DISTRICT default to the existing municipality's own. Its responsible subject is
# the one of type Mesto, only municipalities without city parts are supported; others of the municipality (Iný subjekt,
# e.g. its city police) are left as they are. It has to be named NAME too: Triage finds the organization and its users
# by the responsible subject's name, and the group and the 700 trigger by the municipality's.
#
# existing_records describes what is reused and the municipalities named NAME in other districts, which are not, the
# rake tasks show it and ask to confirm. The issues of an existing
# municipality that are not in Triage are hidden while it is archived or its responsible subject inactive (see
# Issue#archived?), the activation shows them again and opens them to comments and changes, they may need importing
# into Triage (import_mode) first.
#
# Expects name, district_name and @boundary_id.
module ResponsibleSubjects::MunicipalitySetup
  RESPONSIBLE_SUBJECT_TYPE = "Mesto"

  def boundary
    @boundary ||= if @boundary_id.present?
      MunicipalityBoundary.find_by(id: @boundary_id)
    else
      existing_boundary
    end
  end

  def district
    @district ||= if district_name.present?
      District.where("lower(name) = lower(?)", district_name).first
    else
      existing_municipality&.district
    end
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
    @municipalities_in_other_districts ||= if name.blank? || district_name.blank? || district.nil?
      []
    else
      municipalities_named_name.where.not(id: existing_municipalities.map(&:id)).order(:id).to_a
    end
  end

  # what the activation reuses, with what may need doing before it, for the confirmation
  def existing_records
    [
      *municipalities_in_other_districts.map { "Portal: municipality of the same name in another district, left as it is: #{describe_municipality(_1)}" },
      *existing_municipality_records
    ]
  end

  private

  def existing_municipality_records
    return [] unless existing_municipality

    [
      "Portal: existing municipality #{describe_municipality(existing_municipality)}",
      if existing_responsible_subject
        "Portal: existing responsible subject #{describe_responsible_subject(existing_responsible_subject)}"
      else
        "Portal: the municipality has no #{RESPONSIBLE_SUBJECT_TYPE} responsible subject, creates #{name}"
      end,
      *other_responsible_subjects.map { "Portal: other responsible subject of the municipality, left as it is: #{describe_responsible_subject(_1)}" },
      *issues_not_in_triage_warning
    ]
  end

  def existing_municipalities
    @existing_municipalities ||= if name.blank? || (district_name.present? && district.nil?)
      []
    else
      scope = municipalities_named_name
      scope = scope.where(district: district) if district_name.present?
      scope.order(:id).to_a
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
    municipality_responsible_subjects.where.not(id: existing_responsible_subjects.map(&:id)).order(:id).to_a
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
      errors << "Several municipalities are named #{name}#{" in #{district.name}" if district_name.present?}: " \
                "#{existing_municipalities.map { describe_municipality(_1) }.join("; ")}, this task cannot tell them apart" \
                "#{", pass the DISTRICT of the one to activate" if district_name.blank?}"
    elsif existing_municipality
      errors.concat(existing_municipality_errors)
    elsif name.present? && responsible_subjects_named_name.exists?
      errors << "Responsible subject #{name} already exists"
    end

    errors << "Responsible subject type #{RESPONSIBLE_SUBJECT_TYPE} does not exist" unless responsible_subjects_type
    errors << "District #{district_name.inspect} does not exist, use one of: #{District.order(:name).pluck(:name).join(", ")}" unless district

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
    errors = []
    if existing_municipality.name != name
      errors << "Municipality #{existing_municipality.name} (#{existing_municipality.id}) is named differently than " \
                "#{name.inspect}, pass NAME=#{existing_municipality.name.inspect}, Triage gets its exact name"
    end
    errors << "Municipality #{name} (#{existing_municipality.id}) is already active" if existing_municipality.active?
    if existing_municipality.has_municipality_districts?
      errors << "Municipality #{name} (#{existing_municipality.id}) has city parts, which this task does not support"
    end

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

    other_named = responsible_subjects_named_name.where.not(id: existing_responsible_subject&.id)
    other_named.each do |responsible_subject|
      errors << if responsible_subject.municipality_id == existing_municipality.id && responsible_subject.municipality_district_id.nil?
        "Responsible subject #{name} (#{responsible_subject.id}) of municipality #{name} is of type " \
          "#{responsible_subject.responsible_subjects_type&.name.inspect}, only #{RESPONSIBLE_SUBJECT_TYPE} is supported"
      else
        "Responsible subject #{name} (#{responsible_subject.id}) already exists, it is not the one of municipality #{name} (#{existing_municipality.id})"
      end
    end

    errors
  end

  def issues_not_in_triage_warning
    issues = Issue.where(municipality: existing_municipality)
    issues = issues.or(Issue.where(responsible_subject: existing_responsible_subject)) if existing_responsible_subject
    by_state = issues.where(triage_external_id: nil, resolution_external_id: nil).joins(:state).group("issues_states.name").count
    return [] if by_state.empty?

    states = by_state.sort_by { |state, count| [ -count, state ] }.map { |state, count| "#{state} #{count}" }
    [
      "Issues not in Triage: #{by_state.values.sum} (#{states.join(", ")}), of the municipality and its responsible " \
      "subject. Once it is active, all but the archived ones (state Archivovaný) are public and open to comments and " \
      "changes, they may need importing into Triage (import_mode): restrict public access to Triage and the " \
      "Backoffices before going on"
    ]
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
