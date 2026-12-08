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

  def admin_triage_user_link(user)
    return "–" if user.external_id.blank?
    return user.external_id.to_s if ENV["TRIAGE_ZAMMAD_URL"].blank?

    link_to user.external_id, URI.join(ENV["TRIAGE_ZAMMAD_URL"], "#user/profile/#{user.external_id}").to_s, target: "_blank", rel: "noopener"
  end
end
