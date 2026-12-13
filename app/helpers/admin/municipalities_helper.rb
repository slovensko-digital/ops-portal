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

  def admin_municipality_state(record)
    tag.span(ADMIN_MUNICIPALITY_STATES.fetch(record.state), class: "badge badge-#{record.state}")
  end
end
