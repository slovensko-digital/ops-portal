class Admin::ResponsibleSubjectsController < ApplicationController
  layout "admin"

  def index
    @filter = ResponsibleSubject::AdminFilter.new(**filter_params)
    @responsible_subjects = @filter.responsible_subjects.with_issues_count.page(params[:page]).per(50)
    @types = ResponsibleSubjects::Type.order(:name).pluck(:name, :id)
  end

  def show
    @responsible_subject = ResponsibleSubject.includes(:responsible_subjects_type, :district, :municipality, :municipality_district).find(params[:id])
    @portal_users = @responsible_subject.portal_users.includes(:responsible_subject).order(:email)
    @issue_state_counts = Issues::StateCounts.new(@responsible_subject.issues)
  end

  private

  def filter_params
    params.slice(:query, :type_id, :plan, :state).permit(:query, :type_id, :plan, :state).to_h.symbolize_keys
  end
end
