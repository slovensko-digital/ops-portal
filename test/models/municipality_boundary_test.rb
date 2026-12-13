require "test_helper"

class MunicipalityBoundaryTest < ActiveSupport::TestCase
  test "bounds are the south-west and north-east corners of the boundary" do
    bounds = MunicipalityBoundary.with_bounds.find(municipality_boundaries(:bratislava).id).bounds

    assert_in_delta 48.0347, bounds[0][0]
    assert_in_delta 17.0098, bounds[0][1]
    assert_in_delta 48.2347, bounds[1][0]
    assert_in_delta 17.2098, bounds[1][1]
  end

  test "a municipality boundary is matched by its municipality, a district boundary by its district" do
    assert_predicate municipality_boundaries(:bratislava), :matched?
    assert_not_predicate municipality_boundaries(:unmatched_municipality), :matched?
    assert_predicate municipality_boundaries(:stare_mesto), :matched?
    assert_not_predicate municipality_boundaries(:bratislava_unmatched_district), :matched?
  end

  test "map features carry the names and flags shown on the map and the outline as GeoJSON" do
    boundary = municipality_boundaries(:stare_mesto)

    feature = MunicipalityBoundary.where(id: boundary.id).map_features(zoom: 12).sole

    assert_equal "district", feature.boundary_kind
    assert_equal "Bratislava", feature.municipality_name
    assert_equal true, feature.municipality_active
    assert_equal "Staré Mesto", feature.municipality_district_name
    assert_predicate feature, :matched?
    assert_equal "Polygon", JSON.parse(feature.geojson)["type"]
  end

  test "map features are simplified more when zoomed out" do
    boundary = municipality_boundaries(:unmatched_municipality)

    points = ->(zoom) { JSON.parse(MunicipalityBoundary.where(id: boundary.id).map_features(zoom: zoom).sole.geojson)["coordinates"].first.size }

    assert_equal 6, points.call(19)
    assert_equal 5, points.call(5)
  end

  test "the municipality boundary at a location is an unmatched one before a matched one" do
    unmatched = municipality_boundaries(:unmatched_municipality)
    matched = MunicipalityBoundary.create!(boundary_kind: "municipality", municipality: municipalities(:trencin), boundary: unmatched.boundary)

    assert_equal unmatched, MunicipalityBoundary.boundary_at("municipality", 48.5, 17.5)
    unmatched.destroy!
    assert_equal matched, MunicipalityBoundary.boundary_at("municipality", 48.5, 17.5)
  end

  test "the municipality boundary at a location skips city parts' boundaries and is nil outside of them" do
    # inside the unmatched Bratislava district boundary, which lies inside Bratislava
    assert_equal municipality_boundaries(:bratislava), MunicipalityBoundary.boundary_at("municipality", 48.08, 17.15)
    assert_nil MunicipalityBoundary.boundary_at("municipality", 49.5, 21.5)
    assert_nil MunicipalityBoundary.boundary_at("municipality", nil, 17.5)
  end

  test "the district boundary at a location is an unmatched one before a matched one, and skips municipality boundaries" do
    unmatched = municipality_boundaries(:bratislava_unmatched_district)
    matched = MunicipalityBoundary.create!(boundary_kind: "district", municipality: municipalities(:bratislava),
                                           municipality_district: municipality_districts(:Vrakuňa), boundary: unmatched.boundary)

    assert_equal unmatched, MunicipalityBoundary.boundary_at("district", 48.08, 17.15)
    unmatched.destroy!
    assert_equal matched, MunicipalityBoundary.boundary_at("district", 48.08, 17.15)
    # inside Bratislava only
    assert_nil MunicipalityBoundary.boundary_at("district", 48.2, 17.1)
  end

  test "a district boundary maps to a city part and to its municipality" do
    boundary = municipality_boundaries(:bratislava_unmatched_district)
    vrakuna = municipality_districts(:Vrakuňa)

    boundary.map_to(vrakuna)

    assert_equal [ "district", municipalities(:bratislava), vrakuna ], [ boundary.boundary_kind, boundary.municipality, boundary.municipality_district ]
    assert_predicate boundary, :matched?
  end

  test "a municipality boundary maps to a municipality" do
    boundary = municipality_boundaries(:unmatched_municipality)
    trencin = municipalities(:trencin)

    boundary.map_to(trencin)

    assert_equal [ "municipality", trencin, nil ], [ boundary.boundary_kind, boundary.municipality, boundary.municipality_district ]
    assert_predicate boundary, :matched?
  end

  test "a boundary mapped to nothing keeps its kind and is unmatched" do
    boundary = municipality_boundaries(:ruzinov)

    boundary.map_to(nil)

    assert_equal [ "district", nil, nil ], [ boundary.boundary_kind, boundary.municipality, boundary.municipality_district ]
    assert_not_predicate boundary, :matched?
  end

  test "a boundary does not map to a record of another kind" do
    assert_raises(ArgumentError) { municipality_boundaries(:unmatched_municipality).map_to(municipality_districts(:Vrakuňa)) }
    assert_raises(ArgumentError) { municipality_boundaries(:stare_mesto).map_to(municipalities(:trencin)) }
    assert_raises(ArgumentError) { municipality_boundaries(:trencin).map_to(districts(:ba_kraj)) }
  end
end
