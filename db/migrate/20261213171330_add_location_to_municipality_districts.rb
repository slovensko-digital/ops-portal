# A point inside the city part, like a municipality's: the district boundary import matches the city part's boundary by it
class AddLocationToMunicipalityDistricts < ActiveRecord::Migration[8.1]
  def change
    add_column :municipality_districts, :latitude, :float
    add_column :municipality_districts, :longitude, :float
  end
end
