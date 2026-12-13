class AddUniqueIndexOnMunicipalityNameInDistrict < ActiveRecord::Migration[8.1]
  # A municipality's name is unique in its kraj, ignoring case, as Municipality validates in the admin: the activation
  # (ResponsibleSubjects::MunicipalitySetup) finds the municipality by them. Municipalities without a kraj are not checked.
  def change
    add_index :municipalities, "district_id, lower(name)", unique: true, name: "index_municipalities_on_district_id_and_lower_name"
  end
end
