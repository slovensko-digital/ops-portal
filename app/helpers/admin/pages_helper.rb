# Formatting shared by the admin lists and their records.
module Admin::PagesHelper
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

  # a user or a responsible subject, both are Triage users
  def admin_triage_user_link(record)
    record.external_id.present? ? link_to_triage(record.external_id, triage_user_path(record.external_id)) : "–"
  end

  def admin_list(values)
    values.presence&.join(", ") || "–"
  end
end
