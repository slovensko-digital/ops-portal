# Filters responsible subjects listed in the admin. A blank value keeps all of them. The query matches a part of the
# subject name, the name or the email, ignoring case and accents.
class ResponsibleSubject::AdminFilter
  PLANS = %w[pro basic].freeze
  STATES = %w[active archived].freeze

  attr_reader :query, :type_id, :plan, :state

  def initialize(query: nil, type_id: nil, plan: nil, state: nil)
    @query = query.to_s.strip
    @type_id = type_id.to_s.presence_in(ResponsibleSubjects::Type.pluck(:id).map(&:to_s))
    @plan = plan.presence_in(PLANS)
    @state = state.presence_in(STATES)
  end

  def responsible_subjects
    scope = ResponsibleSubject.includes(:responsible_subjects_type, :municipality, :municipality_district)
      .order(Arel.sql("responsible_subjects.subject_name COLLATE unicode"), :id)
    scope = scope.where(responsible_subjects_type_id: type_id) if type_id
    scope = scope.where(pro: plan == "pro") if plan
    scope = scope.where(active: state == "active") if state
    scope = matching(scope) if query.present?
    scope
  end

  private

  def matching(scope)
    scope.where(<<~SQL, query: "%#{ResponsibleSubject.sanitize_sql_like(query)}%")
      unaccent(responsible_subjects.subject_name) ILIKE unaccent(:query)
        OR unaccent(responsible_subjects.name) ILIKE unaccent(:query)
        OR responsible_subjects.email ILIKE :query
    SQL
  end
end
