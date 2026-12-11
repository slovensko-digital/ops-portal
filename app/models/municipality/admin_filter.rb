# Filters municipalities listed in the admin. A blank value keeps all of them. The query matches a part of the name or
# of an alias, ignoring case and accents. district_id is the kraj.
class Municipality::AdminFilter
  attr_reader :query, :district_id, :state

  def initialize(query: nil, district_id: nil, state: nil)
    @query = query.to_s.strip
    @district_id = district_id.to_s.presence_in(District.pluck(:id).map(&:to_s))
    @state = state.presence_in(Municipality::STATES)
  end

  def municipalities
    scope = Municipality.includes(:district).alphabetical.order(:id)
    scope = scope.where(district_id: district_id) if district_id
    scope = scope.in_state(state) if state
    scope = matching(scope) if query.present?
    scope
  end

  private

  def matching(scope)
    scope.where(<<~SQL, query: "%#{Municipality.sanitize_sql_like(query)}%")
      unaccent(municipalities.name) ILIKE unaccent(:query)
        OR unaccent(array_to_string(municipalities.aliases, ' ')) ILIKE unaccent(:query)
    SQL
  end
end
