module Admin::UsersHelper
  ADMIN_USER_TYPES = { "User::Citizen" => "Občan", "User::ResponsibleSubject" => "Zodpovedný subjekt" }.freeze
  ADMIN_USER_STATUSES = { "unverified" => "Neoverený e-mail", "verified" => "Overený", "closed" => "Zrušený účet" }.freeze

  def admin_user_type(user)
    ADMIN_USER_TYPES.fetch(user.type, user.type.presence || "–")
  end

  def admin_user_status(user)
    ADMIN_USER_STATUSES.fetch(user.status, user.status)
  end

  def admin_time(time)
    time ? l(time.in_time_zone, format: "%-d. %-m. %Y %H:%M") : "–"
  end

  def admin_yes_no(value)
    value ? "áno" : "nie"
  end

  # the first page, the current page and the last page, with a gap (:gap) where pages are skipped
  def admin_pagination_pages(collection)
    pages = [ 1, collection.current_page, collection.total_pages ].uniq.sort
    pages.each_with_index.flat_map { |page, index| index > 0 && page - pages[index - 1] > 1 ? [ :gap, page ] : [ page ] }
  end

  def admin_triage_user_link(user)
    user.external_id.present? ? link_to_triage(user.external_id, triage_user_path(user.external_id)) : "–"
  end
end
