# Filters users listed in the admin. A blank value keeps all users. The query matches a part of the email,
# the name or the name of the user's responsible subject, ignoring case and accents.
class User::AdminFilter
  TYPES = %w[User::Citizen User::ResponsibleSubject].freeze
  BANNED = %w[true false].freeze

  attr_reader :query, :type, :status, :banned

  def initialize(query: nil, type: nil, status: nil, banned: nil)
    @query = query.to_s.strip
    @type = type.presence_in(TYPES)
    @status = status.presence_in(User.statuses.keys)
    @banned = banned.presence_in(BANNED)
  end

  def users
    scope = User.left_joins(:responsible_subject).includes(:responsible_subject).order(created_at: :desc, id: :desc)
    scope = scope.where(type: type) if type
    scope = scope.where(status: status) if status
    scope = scope.where(banned: banned == "true") if banned
    scope = matching(scope) if query.present?
    scope
  end

  private

  def matching(scope)
    scope.where(<<~SQL, query: "%#{User.sanitize_sql_like(query)}%")
      users.email ILIKE :query
        OR unaccent(concat_ws(' ', users.firstname, users.lastname)) ILIKE unaccent(:query)
        OR unaccent(users.display_name) ILIKE unaccent(:query)
        OR unaccent(responsible_subjects.subject_name) ILIKE unaccent(:query)
    SQL
  end
end
