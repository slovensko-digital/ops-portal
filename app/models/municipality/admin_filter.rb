# Filters municipalities listed in the admin. A blank value keeps all of them. The query matches a part of the name or
# of an alias, ignoring case and accents.
class Municipality::AdminFilter
  attr_reader :query, :state

  def initialize(query: nil, state: nil)
    @query = query.to_s.strip
    @state = state.presence_in(Municipality::STATES)
  end

  def municipalities
    scope = Municipality.includes(:district).alphabetical.order(:id)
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
