# The municipality MUNICIPALITY_ID the tasks of lib/tasks/responsible_subjects.rake work on, see /admin/municipalities,
# and its responsible subject of type Mesto, the one of the municipality as a whole. The municipality's name is NAME in
# the tasks: its responsible subject is named NAME, and in Triage its group, 700 trigger and organization. Triage finds
# the organization and its users by the responsible subject's name, and the group and the 700 trigger by the
# municipality's, so the tasks need the two to be the same.
#
# Expects @municipality_id.
module ResponsibleSubjects::MunicipalityLookup
  RESPONSIBLE_SUBJECT_TYPE = "Mesto"

  # the municipality MUNICIPALITY_ID, nil when it is missing or there is none
  def municipality
    return @municipality if defined?(@municipality)

    @municipality = (Municipality.find_by(id: @municipality_id) if @municipality_id.to_s.match?(/\A\d+\z/))
  end

  # the municipality's name, nil without the municipality
  def name
    municipality&.name
  end

  # the Mesto responsible subject of the municipality, nil when there is none or more than one
  def existing_responsible_subject
    existing_responsible_subjects.first if existing_responsible_subjects.one?
  end

  private

  def existing_responsible_subjects
    @existing_responsible_subjects ||= if municipality
      municipality_responsible_subjects.where(responsible_subjects_type: responsible_subjects_type).order(:id).to_a
    else
      []
    end
  end

  def municipality_responsible_subjects
    ResponsibleSubject.where(municipality: municipality)
  end

  def responsible_subjects_type
    @responsible_subjects_type ||= ResponsibleSubjects::Type.find_by(name: RESPONSIBLE_SUBJECT_TYPE)
  end

  # why there is no municipality, nil when there is one
  def municipality_lookup_error
    if @municipality_id.blank?
      "MUNICIPALITY_ID is missing, find it in /admin/municipalities"
    elsif municipality.nil?
      "Municipality #{@municipality_id} does not exist, find its id in /admin/municipalities"
    end
  end

  # why the municipality has no single Mesto responsible subject, nil when it has one
  def responsible_subject_lookup_error
    if existing_responsible_subjects.many?
      "Municipality #{name} has several #{RESPONSIBLE_SUBJECT_TYPE} responsible subjects " \
        "(#{existing_responsible_subjects.map(&:id).join(", ")}), this task works on only one"
    elsif existing_responsible_subjects.empty?
      "Municipality #{name} (#{municipality.id}) has no #{RESPONSIBLE_SUBJECT_TYPE} responsible subject"
    end
  end

  def responsible_subject_name_error(responsible_subject)
    return if responsible_subject.subject_name == name

    "Responsible subject #{responsible_subject.subject_name.inspect} (#{responsible_subject.id}) of municipality " \
      "#{name} is not named #{name}. Triage finds the organization and its users by the responsible subject's " \
      "name and the group and the 700 trigger by the municipality's, this task needs them to be the same"
  end
end
