module Admin::UsersHelper
  ADMIN_USER_TYPES = { "User::Citizen" => "Občan", "User::ResponsibleSubject" => "Zodpovedný subjekt" }.freeze
  ADMIN_USER_STATUSES = { "unverified" => "Neoverený e-mail", "verified" => "Overený", "closed" => "Zrušený účet" }.freeze

  def admin_user_type(user)
    ADMIN_USER_TYPES.fetch(user.type, user.type.presence || "–")
  end

  def admin_user_status(user)
    ADMIN_USER_STATUSES.fetch(user.status, user.status)
  end
end
