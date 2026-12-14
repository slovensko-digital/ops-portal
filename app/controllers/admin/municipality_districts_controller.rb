class Admin::MunicipalityDistrictsController < ApplicationController
  layout "admin"

  def show
    @municipality = Municipality.find(params[:municipality_id])
    @municipality_district = @municipality.municipality_districts.find(params[:id])
    @responsible_subjects = @municipality_district.responsible_subjects.with_issues_count.includes(:responsible_subjects_type, :municipality_district)
      .sort_by { it.subject_name.to_s }
    @issue_state_counts = Issues::StateCounts.new(@municipality_district.issues, archived: @municipality_district.archived?)
    @boundary = @municipality_district.municipality_boundaries.districts.first
    @boundary_at_location = MunicipalityBoundary.boundary_at("district", @municipality_district.latitude, @municipality_district.longitude) if @boundary.nil?
  end
end
