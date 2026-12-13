class Admin::MunicipalityDistrictsController < ApplicationController
  layout "admin"

  def show
    @municipality = Municipality.find(params[:municipality_id])
    @municipality_district = @municipality.municipality_districts.includes(responsible_subjects: :responsible_subjects_type).find(params[:id])
    @boundary = @municipality_district.municipality_boundaries.districts.first
    @boundary_at_location = MunicipalityBoundary.boundary_at("district", @municipality_district.latitude, @municipality_district.longitude) if @boundary.nil?
  end
end
