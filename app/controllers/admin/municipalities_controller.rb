class Admin::MunicipalitiesController < ApplicationController
  layout "admin"

  def index
    @filter = Municipality::AdminFilter.new(**filter_params)
    @municipalities = @filter.municipalities.page(params[:page]).per(50)
    @districts = districts
  end

  def show
    @municipality = Municipality.includes(:district, responsible_subjects: [ :responsible_subjects_type, :municipality_district ]).find(params[:id])
    @municipality_districts = @municipality.municipality_districts.includes(:responsible_subjects).alphabetical
  end

  def new
    @municipality = Municipality.new
    @districts = districts
  end

  # inactive, the activation (responsible_subjects:activate_basic, activate_pro) activates it
  def create
    @municipality = Municipality.new(municipality_params.merge(active: false))

    if @municipality.save(context: :admin)
      redirect_to admin_municipality_path(@municipality), notice: "Obec #{@municipality.name} bola vytvorená. Spárujte ju s jej hranicou na mape."
    else
      @districts = districts
      render :new, status: :unprocessable_content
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
