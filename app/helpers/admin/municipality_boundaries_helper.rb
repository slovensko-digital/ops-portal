# The mapping of a boundary to a municipality or a city part (MunicipalityBoundary#map_to) in the admin.
module Admin::MunicipalityBoundariesHelper
  def admin_boundary_mapping(boundary)
    if boundary.boundary_kind == "district" && boundary.municipality_district
      "mestská časť #{boundary.municipality_district.municipality.name} – #{boundary.municipality_district.name}"
    elsif boundary.boundary_kind == "municipality" && boundary.municipality
      "obec #{boundary.municipality.name}"
    else
      "nespárovaná"
    end
  end

  # "Žilinský kraj, neaktívna, má hranicu" next to a municipality or a city part in the mapping dialog
  def admin_boundary_mapping_note(record, mapped:)
    [
      (record.district&.name || "bez kraja" if record.is_a?(Municipality)),
      ("neaktívna" if !record.active?),
      ("má hranicu" if mapped)
    ].compact.join(", ")
  end
end
