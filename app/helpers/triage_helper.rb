# Links to Triage that a browser opens. Triage is a Zammad, its pages are routes after the "#".
module TriageHelper
  # The public URL: in the preview TRIAGE_ZAMMAD_URL is the internal network address the portal calls the API on.
  def triage_url(path = "")
    base = ENV["TRIAGE_ZAMMAD_PUBLIC_URL"].presence || ENV["TRIAGE_ZAMMAD_URL"]
    URI.join(base, path).to_s if base.present?
  end

  # The text alone when there is no Triage URL.
  def link_to_triage(text, path)
    url = triage_url(path)
    url ? link_to(text, url, target: "_blank", rel: "noopener") : text.to_s
  end

  # The users list in Triage admin searched for the user's id (manage/:target/:page/:search_query). Only Triage with
  # Elasticsearch understands "id:", without it Zammad searches the text columns and finds no one.
  def triage_user_path(external_id)
    triage_manage_path(:users, external_id)
  end

  # The admin list of target (users, groups, trigger, organizations, roles) in Triage searched for the record's id
  def triage_manage_path(target, id)
    "#manage/#{target}/1/#{ERB::Util.url_encode("id:#{id}")}"
  end
end
