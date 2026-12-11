# The state of a municipality or a city part (Municipality#state, MunicipalityDistrict#state).
module Admin::MunicipalitiesHelper
  ADMIN_MUNICIPALITY_STATES = {
    "active" => "Aktívna",
    "old_portal" => "Aktívna na starom portáli",
    "archived" => "Archivovaná",
    "inactive" => "Neaktívna"
  }.freeze

  def admin_municipality_state(record)
    tag.span(ADMIN_MUNICIPALITY_STATES.fetch(record.state), class: "badge badge-#{record.state}")
  end
end
