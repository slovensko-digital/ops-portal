class Admin::MunicipalityDistrictsController < ApplicationController
  layout "admin"

  def show
    @municipality = Municipality.find(params[:municipality_id])
    @municipality_district = @municipality.municipality_districts.includes(responsible_subjects: :responsible_subjects_type).find(params[:id])
  end
end
