require "test_helper"

class Municipality::AdminFilterTest < ActiveSupport::TestCase
  test "keeps all municipalities when nothing is filtered and ignores unknown values" do
    assert_equal Municipality.count, Municipality::AdminFilter.new.municipalities.count
    assert_equal Municipality.count, Municipality::AdminFilter.new(query: "  ", state: "").municipalities.count
    assert_equal Municipality.count, Municipality::AdminFilter.new(state: "deleted", district_id: "0").municipalities.count
  end

  test "finds municipalities by a part of the name, ignoring case and accents" do
    assert_municipalities %i[banska_bystrica], query: "BANSKA bystr"
    assert_municipalities %i[Vinodol], query: "vinod"
  end

  test "finds municipalities by an alias" do
    municipalities(:Vinodol).update_columns(aliases: [ "Vínny Dol" ])

    assert_municipalities %i[Vinodol], query: "vinny dol"
  end

  test "treats LIKE wildcards in the query as plain characters" do
    assert_municipalities [], query: "%"
    assert_municipalities [], query: "Vin_dol"
  end

  test "filters by state" do
    municipalities(:Vinodol).update_columns(active: false, archived: true)
    municipalities(:Rajec).update_columns(active: false, archived: false)

    assert_municipalities %i[Vinodol], state: "archived"
    assert_municipalities %i[Rajec], state: "inactive"
    assert_municipalities %i[Želiezovce], state: "old_portal", query: "zeliezovce"
    assert_municipalities [], state: "active", query: "zeliezovce"
    assert_municipalities %i[bratislava], state: "active", query: "bratislava"
  end

  test "filters by kraj" do
    kraj = districts(:bb_kraj)

    assert_equal Municipality.where(district: kraj).sort_by(&:id), Municipality::AdminFilter.new(district_id: kraj.id.to_s).municipalities.sort_by(&:id)
    assert_municipalities %i[banska_bystrica], district_id: kraj.id.to_s, query: "bystrica"
  end

  test "lists municipalities alphabetically" do
    names = Municipality::AdminFilter.new(query: "bystrica").municipalities.map(&:name)

    assert_equal [ "Banská Bystrica", "Bystričany", "Považská Bystrica" ], names
  end

  private

  def assert_municipalities(names, **filter)
    assert_equal names.map { municipalities(it) }.sort_by(&:id), Municipality::AdminFilter.new(**filter).municipalities.sort_by(&:id)
  end
end
