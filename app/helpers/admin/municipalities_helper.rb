# The state of a municipality or a city part (Municipality#state, MunicipalityDistrict#state).
module Admin::MunicipalitiesHelper
  ADMIN_MUNICIPALITY_STATES = {
    "active" => "Aktívna",
    "old_portal" => "Aktívna na starom portáli",
    "archived" => "Archivovaná",
    "inactive" => "Neaktívna"
  }.freeze

  # of a municipality or a city part
  def admin_municipality_location(record)
    if record.latitude.nil? || record.longitude.nil?
      "–"
    else
      "#{record.latitude}, #{record.longitude}"
    end
  end

  # since when the issues of an archived municipality are imported into Triage when it is activated, "1. 1. 2020"
  def admin_triage_import_from
    l(ResponsibleSubjects::MunicipalitySetup::TRIAGE_IMPORT_FROM, format: "%-d. %-m. %Y")
  end

  def admin_municipality_state(record)
    tag.span(ADMIN_MUNICIPALITY_STATES.fetch(record.state), class: "badge badge-#{record.state}")
  end
end
