require "test_helper"

class MunicipalityTest < ActiveSupport::TestCase
  # inside the ruzinov municipality boundary fixture
  RUZINOV_POINT = [ 48.155, 17.165 ].freeze

  test "find_by_coordinates returns nil when latitude or longitude is blank" do
    assert_equal [ nil, nil ], Municipality.find_by_coordinates(nil, 17.0)
    assert_equal [ nil, nil ], Municipality.find_by_coordinates(48.0, nil)
  end

  test "find_by_coordinates returns municipality when point is inside municipality boundary" do
    municipality = municipalities("banska_bystrica")

    m, d = Municipality.find_by_coordinates(municipality.latitude, municipality.longitude)
    assert_equal [ municipality, nil ], [ m, d ]
  end

  test "find_by_coordinates returns municipality district when point is inside district boundary" do
    municipality = municipalities("bratislava")
    district = municipality_districts("stare_mesto_ba")

    m, d = Municipality.find_by_coordinates(municipality.latitude, municipality.longitude)
    assert_equal [ municipality, district ], [ m, d ]
  end

  test "find_by_coordinates returns nil when municipality is inactive" do
    municipality = municipalities("banska_bystrica")
    municipality.update!(active: false)

    m, d = Municipality.find_by_coordinates(municipality.latitude, municipality.longitude)
    assert_equal [ nil, nil ], [ m, d ]
  end

  test "find_by_coordinates returns nil, district when district is inactive" do
    municipality = municipalities("bratislava")
    district = municipality_districts("Ružinov")
    district.update!(active: false)

    m, d = Municipality.find_by_coordinates(*RUZINOV_POINT)
    assert_equal [ nil, district ], [ m, d ]
  end

  test "find_by_coordinates returns municipality district when whitelisted street is provided for inactive district" do
    municipality = municipalities("bratislava")
    district = municipality_districts("Ružinov")
    district.update!(active: false)
    municipality.streets.create(name: "Cesta mládeže", whitelisted: true)

    m, d = Municipality.find_by_coordinates(*RUZINOV_POINT, street: "Cesta mládeže")
    assert_equal [ municipality, district ], [ m, d ]
  end

  test "find_by_coordinates returns nil, district when street is not whitelisted for inactive district" do
    municipality = municipalities("bratislava")
    district = municipality_districts("Ružinov")
    district.update!(active: false)
    municipality.streets.create(name: "Búdková", whitelisted: false)

    m, d = Municipality.find_by_coordinates(*RUZINOV_POINT, street: "Cesta mládeže")
    assert_equal [ nil, district ], [ m, d ]
  end

  test "find_by_coordinates returns nil when point is outside all boundaries" do
    m, d = Municipality.find_by_coordinates(0.0, 0.0)
    assert_equal [ nil, nil ], [ m, d ]
  end

  test "state puts an active municipality before an archived one and tells the old portal apart" do
    municipality = municipalities(:bratislava)

    {
      { active: true, active_on_old_portal: false, archived: false } => "active",
      { active: true, active_on_old_portal: true, archived: false } => "old_portal",
      { active: true, active_on_old_portal: false, archived: true } => "active",
      { active: false, active_on_old_portal: true, archived: true } => "archived",
      { active: false, active_on_old_portal: false, archived: false } => "inactive"
    }.each do |attributes, state|
      municipality.update_columns(attributes)

      assert_equal state, municipality.state, attributes.inspect
      assert_equal [ state ], Municipality::STATES.select { Municipality.in_state(it).include?(municipality) }, attributes.inspect
    end
  end

  test "a municipality created in the admin needs a name unique in its kraj, ignoring case" do
    rajec = municipalities(:Rajec)

    municipality = Municipality.new(name: "RAJEC", district: rajec.district, latitude: 48.2, longitude: 17.1)
    assert_not municipality.valid?(:admin)
    assert_includes municipality.errors.details[:name], { error: :taken }

    municipality.district = districts(:ba_kraj)
    assert municipality.valid?(:admin)
  end

  test "a municipality created in the admin cannot take another municipality's alias" do
    municipality = Municipality.new(name: "Rajec", district: districts(:ba_kraj), aliases_text: "rajec-ba, rajec")

    assert_not municipality.valid?(:admin)
    assert_includes municipality.errors.details[:aliases_text], { error: :aliases_taken, aliases: "rajec" }
  end

  test "a municipality created in the admin needs a location" do
    municipality = Municipality.new(name: "Nižná", district: districts(:za_kraj))

    assert_not municipality.valid?(:admin)
    assert_includes municipality.errors.details[:latitude], { error: :blank }
    assert_includes municipality.errors.details[:longitude], { error: :blank }
  end

  test "a municipality saved outside of the admin is not validated for a unique name and aliases" do
    rajec = municipalities(:Rajec)

    assert Municipality.new(name: "Rajec", district: rajec.district, aliases: rajec.aliases).valid?
  end

  test "the database refuses a second municipality of the same name in a kraj, ignoring case" do
    rajec = municipalities(:Rajec)

    assert_raises(ActiveRecord::RecordNotUnique) { Municipality.create!(name: "RAJEC", district: rajec.district) }
    assert Municipality.create!(name: "Rajec", district: districts(:ba_kraj))
    # a kraj is not required outside of the admin, municipalities without one are not checked
    assert Municipality.create!(name: "Rajec") && Municipality.create!(name: "Rajec")
  end

  test "a municipality keeps its name stripped and its aliases stripped, without blank and repeated ones" do
    municipality = Municipality.new(name: " Nižná ", aliases_text: " nizna, Nižná,, nizna ")

    assert_equal "Nižná", municipality.name
    assert_equal [ "nizna", "Nižná" ], municipality.aliases
    assert_equal "nizna, Nižná", municipality.aliases_text
  end
end
