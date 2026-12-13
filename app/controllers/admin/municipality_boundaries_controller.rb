class Admin::MunicipalityBoundariesController < ApplicationController
  layout "admin_map"

  def index
    @filter = MunicipalityBoundary::AdminFilter.new(**filter_params)

    respond_to do |format|
      format.html do
        @selected_boundary = MunicipalityBoundary.with_bounds.find_by(id: params[:boundary])
        @municipalities = Municipality.with_boundaries.alphabetical
        @districts_by_municipality_id = MunicipalityDistrict.with_boundaries.alphabetical.group_by(&:municipality_id)
      end
      format.json { @boundaries = @filter.boundaries.map_features(zoom: params[:z]) }
    end
  end

  def show
    @boundary = MunicipalityBoundary.includes(:municipality, :municipality_district).find(params[:id])
  end

  # the mapping dialog of the detail panel: every municipality, or every city part for a district boundary, those
  # without a boundary too
  def edit
    @boundary = MunicipalityBoundary.includes(:municipality, :municipality_district).find(params[:id])
    if @boundary.boundary_kind == "district"
      @districts_by_municipality_id = MunicipalityDistrict.alphabetical.group_by(&:municipality_id)
      @municipalities = Municipality.where(id: @districts_by_municipality_id.keys).alphabetical.order(:id)
      @mapped_district_ids = MunicipalityBoundary.districts.distinct.pluck(:municipality_district_id).to_set
    else
      @municipalities = Municipality.includes(:district).alphabetical.order(:id)
      @mapped_municipality_ids = MunicipalityBoundary.municipalities.distinct.pluck(:municipality_id).to_set
    end
    render layout: false
  end

  def update
    boundary = MunicipalityBoundary.find(params[:id])
    boundary.map_to(mapping_target(boundary))
    boundary.save!

    redirect_to return_to(boundary), notice: "Hranica #{boundary.id} je #{mapping_description(boundary)}."
  end

  private

  def filter_params
    params
      .slice(:kinds, :matched, :active, :municipality_ids, :municipality_district_ids, :bbox)
      .permit(:bbox, kinds: [], matched: [], active: [], municipality_ids: [], municipality_district_ids: [])
      .to_h.symbolize_keys
  end

  # "municipality:12" for a municipality boundary, "municipality_district:5" for a district one, or blank, which
  # unmaps the boundary
  def mapping_target(boundary)
    type, id = params[:target].to_s.split(":", 2)
    case [ boundary.boundary_kind, type ]
    in [ _, nil ] then nil
    in [ "municipality", "municipality" ] then Municipality.find(id)
    in [ "district", "municipality_district" ] then MunicipalityDistrict.find(id)
    else raise ActionController::BadRequest, "a #{boundary.boundary_kind} boundary does not map to #{params[:target].inspect}"
    end
  end

  def mapping_description(boundary)
    if boundary.municipality_district
      "spárovaná s mestskou časťou #{boundary.municipality.name} – #{boundary.municipality_district.name}"
    elsif boundary.municipality
      "spárovaná s obcou #{boundary.municipality.name}"
    else
      "nespárovaná"
    end
  end

  # the map as it was, with its filter, the boundary stays selected
  def return_to(boundary)
    url = URI.parse(params[:return_to].to_s)
    query = url.path == admin_municipality_boundaries_path ? Rack::Utils.parse_nested_query(url.query) : {}
    admin_municipality_boundaries_path(query.merge("boundary" => boundary.id))
  rescue URI::InvalidURIError
    admin_municipality_boundaries_path(boundary: boundary.id)
  end
end
