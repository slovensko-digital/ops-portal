class Admin::MunicipalitiesController < ApplicationController
  layout "admin"

  def index
    @filter = Municipality::AdminFilter.new(**filter_params)
    @municipalities = @filter.municipalities.page(params[:page]).per(50)
    @districts = District.order(Arel.sql("name COLLATE unicode")).pluck(:name, :id)
  end

  def show
    @municipality = Municipality.includes(:district, :users, responsible_subjects: [ :responsible_subjects_type, :municipality_district ]).find(params[:id])
    @municipality_districts = @municipality.municipality_districts.includes(:responsible_subjects).alphabetical
  end

  private

  def filter_params
    params.slice(:query, :district_id, :state).permit(:query, :district_id, :state).to_h.symbolize_keys
  end
end
