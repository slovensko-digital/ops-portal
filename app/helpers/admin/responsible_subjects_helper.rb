module Admin::ResponsibleSubjectsHelper
  ADMIN_RESPONSIBLE_SUBJECT_PLANS = { "pro" => "PRO", "basic" => "BASIC" }.freeze
  ADMIN_RESPONSIBLE_SUBJECT_STATES = { "active" => "Aktívny", "archived" => "Archivovaný" }.freeze

  def admin_responsible_subject_plan(responsible_subject)
    plan = responsible_subject.pro? ? "pro" : "basic"
    tag.span(ADMIN_RESPONSIBLE_SUBJECT_PLANS.fetch(plan), class: "badge badge-#{plan}")
  end

  def admin_responsible_subject_state(responsible_subject)
    state = responsible_subject.active? ? "active" : "archived"
    tag.span(ADMIN_RESPONSIBLE_SUBJECT_STATES.fetch(state), class: "badge badge-#{state}")
  end
end
