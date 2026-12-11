require "test_helper"

class MunicipalityDistrictTest < ActiveSupport::TestCase
  test "state puts an active city part before an archived one" do
    municipality_district = municipality_districts(:Ružinov)

    {
      { active: true, archived: false } => "active",
      { active: true, archived: true } => "active",
      { active: false, archived: true } => "archived",
      { active: false, archived: false } => "inactive"
    }.each do |attributes, state|
      municipality_district.update_columns(attributes)

      assert_equal state, municipality_district.state, attributes.inspect
    end
  end
end
