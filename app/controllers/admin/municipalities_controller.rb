class Admin::MunicipalitiesController < ApplicationController
  layout "admin"

  def index
    @filter = Municipality::AdminFilter.new(**filter_params)
    @municipalities = @filter.municipalities.with_issues_count.page(params[:page]).per(50)
    @districts = districts
  end

  def show
    @municipality = Municipality.includes(:district).find(params[:id])
    @responsible_subjects = @municipality.responsible_subjects.with_issues_count.includes(:responsible_subjects_type, :municipality_district)
      .sort_by { [ it.municipality_district_id ? 1 : 0, it.subject_name.to_s ] }
    @municipality_districts = @municipality.municipality_districts.with_issues_count.includes(:responsible_subjects).alphabetical
    @issue_state_counts = Issues::StateCounts.new(@municipality.issues, archived: @municipality.archived?)
    # its own, not one of its city parts', which carry its id too
    @boundary = @municipality.municipality_boundaries.municipalities.first
    @boundary_at_location = MunicipalityBoundary.boundary_at("municipality", @municipality.latitude, @municipality.longitude) if @boundary.nil?
  end

  def new
    @municipality = Municipality.new
    @districts = districts
  end

  # inactive, the activation (responsible_subjects:activate_basic, activate_pro) activates it
  def create
    @municipality = Municipality.new(municipality_params.merge(active: false))

    if @municipality.save(context: :admin)
      redirect_to admin_municipality_path(@municipality), notice: "Obec bola vytvorená."
    else
      @districts = districts
      render :new, status: :unprocessable_content
    end
  end

  def edit
    @municipality = Municipality.find(params[:id])
    @districts = districts
  end

  # the fields it is created with; the name of an active one stays, Triage finds its group by it
  # (SyncIssueToTriageJob#find_municipality_group)
  def update
    @municipality = Municipality.find(params[:id])
    @municipality.assign_attributes(@municipality.active? ? municipality_params.except(:name) : municipality_params)

    if @municipality.save(context: :admin)
      redirect_to admin_municipality_path(@municipality), notice: "Obec bola upravená."
    else
      @districts = districts
      render :edit, status: :unprocessable_content
    end
  end

  # the municipalities on OpenStreetMap named like the new one, the admin picks its location from them; cached, as
  # Nominatim allows no more than a search a second and the admin's typing searches the same names again
  def locations
    query = params[:query].to_s.squish
    places = Rails.cache.fetch([ "admin/municipalities/locations", query.downcase ], expires_in: 1.day) do
      OsmClient.search_municipalities(query)
    end
    render json: places
  rescue Faraday::Error
    head :bad_gateway
  end

  private

  def districts
    District.order(Arel.sql("name COLLATE unicode")).pluck(:name, :id)
  end

  def filter_params
    params.slice(:query, :district_id, :state).permit(:query, :district_id, :state).to_h.symbolize_keys
  end

  def municipality_params
    params.expect(municipality: [ :name, :district_id, :latitude, :longitude, :aliases_text ])
  end
end
