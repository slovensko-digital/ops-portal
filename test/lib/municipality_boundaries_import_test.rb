require "test_helper"

load Rails.root.join("lib/tasks/municipality_boundaries_import.rake")

class MunicipalityBoundariesImportTest < ActiveSupport::TestCase
  setup do
    MunicipalityBoundary.delete_all
  end

  test "find_municipality can match a municipality by coordinates inside geometry" do
    municipality = municipalities("Piešťany")

    geometry = square_geometry(
      center_lat: municipality.latitude,
      center_lon: municipality.longitude,
      size: 0.001
    )

    assert_equal municipality, send(:find_municipality, {}, geometry: geometry, allow_location_match: true)
  end

  test "connect_municipality_boundaries_by_location assigns staged municipality boundaries" do
    municipality = municipalities("Piešťany")
    boundary = create_municipality_boundary(
      municipality: nil,
      center_lat: municipality.latitude,
      center_lon: municipality.longitude,
      size: 0.001,
      boundary_kind: "municipality"
    )

    assert_nil boundary.municipality

    matched, unmatched, ambiguous = send(:connect_municipality_boundaries_by_location)

    assert_equal [ 1, 0, 0 ], [ matched, unmatched, ambiguous ]
    assert_equal municipality, boundary.reload.municipality
  end

  test "import_boundaries_wkb inserts every boundary in WGS84, without a municipality" do
    piestany = municipalities("Piešťany")
    bratislava = municipalities("bratislava")
    hexes = [ piestany, bratislava ].map { |municipality| zbgis_square_wkb_hex(municipality.latitude, municipality.longitude) }

    send(:import_boundaries_wkb, hexes, boundary_kind: "municipality")

    boundaries = MunicipalityBoundary.order(:id).to_a
    assert_equal 2, boundaries.size
    assert boundaries.all? { _1.boundary_kind == "municipality" && _1.municipality.nil? && _1.municipality_district.nil? }
    [ piestany, bratislava ].zip(boundaries).each do |municipality, boundary|
      assert covers?(boundary, municipality), "the boundary of #{municipality.name} doesn't cover it"
    end
  end

  test "import_boundaries_wkb inserts nothing when a hex string is not valid" do
    valid = zbgis_square_wkb_hex(48.59, 17.83)

    assert_raises(RuntimeError) { send(:import_boundaries_wkb, [ valid, "'); DROP TABLE municipalities; --" ], boundary_kind: "municipality") }
    assert_equal 0, MunicipalityBoundary.count
  end

  test "district import matches by name only when geometry intersects municipality boundary" do
    municipality = municipalities("bratislava")
    district = municipality_districts("stare_mesto_ba")
    municipality_boundary = create_municipality_boundary(
      municipality: municipality,
      center_lat: municipality.latitude,
      center_lon: municipality.longitude,
      size: 0.02,
      boundary_kind: "municipality"
    )

    imported, skipped = send(
      :import_features,
      [ district_feature(name: district.name, center_lat: 0.0, center_lon: 0.0, size: 0.001) ],
      municipality: municipality,
      municipality_boundary: municipality_boundary,
      municipality_hint: municipality.name,
      import_mode: :districts
    )

    assert_equal [ 1, 0 ], [ imported, skipped ]

    imported_boundary = MunicipalityBoundary.district_boundaries.order(:id).last
    assert_equal municipality, imported_boundary.municipality
    assert_nil imported_boundary.municipality_district
  end

  test "district import stores unmatched district boundaries for later manual matching" do
    municipality = municipalities("bratislava")
    municipality_boundary = create_municipality_boundary(
      municipality: municipality,
      center_lat: municipality.latitude,
      center_lon: municipality.longitude,
      size: 0.02,
      boundary_kind: "municipality"
    )

    imported, skipped = send(
      :import_features,
      [ district_feature(name: "Unknown District", center_lat: municipality.latitude, center_lon: municipality.longitude, size: 0.001) ],
      municipality: municipality,
      municipality_boundary: municipality_boundary,
      municipality_hint: municipality.name,
      import_mode: :districts
    )

    assert_equal [ 1, 0 ], [ imported, skipped ]

    imported_boundary = MunicipalityBoundary.district_boundaries.order(:id).last
    assert_equal municipality, imported_boundary.municipality
    assert_nil imported_boundary.municipality_district
  end

  test "city_part_for_boundary matches the city part whose location lies in the boundary, whatever its name in ZBGIS" do
    bratislava = municipalities("bratislava")
    ruzinov = municipality_districts("Ružinov")
    ruzinov.update!(latitude: 48.155, longitude: 17.165)
    part = ZbgisAdminBoundaries::Municipality.new(code: "1", name: "Bratislava-Staré Mesto", wkb_hex: zbgis_square_wkb_hex(48.155, 17.165, size: 0.005))

    assert_equal ruzinov, send(:city_part_for_boundary, bratislava, part)
  end

  test "city_part_for_boundary matches by the name in ZBGIS when no city part with a location lies in the boundary" do
    bratislava = municipalities("bratislava")
    stare_mesto = municipality_districts("stare_mesto_ba")
    part = ZbgisAdminBoundaries::Municipality.new(code: "1", name: "Bratislava-Staré Mesto", wkb_hex: zbgis_square_wkb_hex(48.0, 17.0, size: 0.005))

    assert_equal stare_mesto, send(:city_part_for_boundary, bratislava, part)
  end

  test "city_part_for_boundary matches by the name in ZBGIS and warns when several city parts lie in the boundary" do
    bratislava = municipalities("bratislava")
    stare_mesto = municipality_districts("stare_mesto_ba")
    stare_mesto.update!(latitude: 48.156, longitude: 17.166)
    municipality_districts("Ružinov").update!(latitude: 48.155, longitude: 17.165)
    part = ZbgisAdminBoundaries::Municipality.new(code: "1", name: "Bratislava-Staré Mesto", wkb_hex: zbgis_square_wkb_hex(48.155, 17.165, size: 0.005))

    assert_output(/Bratislava-Staré Mesto contains several city parts: .*Ružinov/) do
      assert_equal stare_mesto, send(:city_part_for_boundary, bratislava, part)
    end
  end

  private

  # a square around the point as ZBGIS has it: WKB in S-JTSK03
  def zbgis_square_wkb_hex(latitude, longitude, size: 0.01)
    ActiveRecord::Base.connection.select_value(ActiveRecord::Base.sanitize_sql([
      "SELECT encode(ST_AsBinary(ST_Transform(ST_MakeEnvelope(?, ?, ?, ?, 4326), ?)), 'hex')",
      longitude - size, latitude - size, longitude + size, latitude + size, ZbgisAdminBoundaries::SRID
    ]))
  end

  def covers?(boundary, municipality)
    ActiveRecord::Base.connection.select_value(ActiveRecord::Base.sanitize_sql([
      "SELECT ST_Covers(boundary, ST_SetSRID(ST_MakePoint(?, ?), 4326)) FROM municipality_boundaries WHERE id = ?",
      municipality.longitude, municipality.latitude, boundary.id
    ]))
  end

  def district_feature(name:, center_lat:, center_lon:, size: 0.1)
    {
      "properties" => { "name" => name },
      "geometry" => square_geometry(center_lat: center_lat, center_lon: center_lon, size: size)
    }
  end

  def square_geometry(center_lat:, center_lon:, size: 0.1)
    min_lon = center_lon - size
    max_lon = center_lon + size
    min_lat = center_lat - size
    max_lat = center_lat + size

    {
      "type" => "Polygon",
      "coordinates" => [
        [
          [ min_lon, min_lat ],
          [ max_lon, min_lat ],
          [ max_lon, max_lat ],
          [ min_lon, max_lat ],
          [ min_lon, min_lat ]
        ]
      ]
    }
  end
end
