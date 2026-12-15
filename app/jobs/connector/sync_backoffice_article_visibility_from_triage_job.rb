class Connector::SyncBackofficeArticleVisibilityFromTriageJob < ApplicationJob
  def perform(tenant, activity_id, hidden, zammad_api_client: Connector::BackofficeZammadEnvironment.client(tenant))
    article_id = tenant.activities.find_by(triage_external_id: activity_id)&.backoffice_external_id
    return unless article_id
    # events can arrive out of order; only the one matching the portal's current state counts
    return if stale?(activity_id, hidden)

    article = zammad_api_client.find_article(article_id)

    if hidden
      hide(article_id, article, zammad_api_client) unless article["internal"]
    elsif article.dig("preferences", "ops_hidden_by_agent")
      show(article_id, article, zammad_api_client)
    end
  end

  private

  def stale?(activity_id, hidden)
    comment = Issues::ResponsibleSubjectComment.find_by(triage_external_id: activity_id)
    comment.present? && comment.hidden != hidden
  end

  def hide(article_id, article, zammad_api_client)
    zammad_api_client.update_article_visibility!(article_id, internal: true, hidden_by_agent: true)
    zammad_api_client.create_internal_note!(article["ticket_id"], "Agent Odkazu pre starostu skryl komentár z #{describe(article)}. Na portáli sa nezobrazuje a nie je možné ho zverejniť.")
  end

  def show(article_id, article, zammad_api_client)
    zammad_api_client.update_article_visibility!(article_id, internal: false, hidden_by_agent: false)
    return unless article["internal"]

    zammad_api_client.create_internal_note!(article["ticket_id"], "Agent Odkazu pre starostu znova zverejnil komentár z #{describe(article)}.")
  end

  def describe(article)
    created_at = Time.zone.parse(article["created_at"]).strftime("%-d. %-m. %Y %H:%M")
    excerpt = Nokogiri::HTML.fragment(article["body"].to_s).text.squish.truncate(80)

    "#{created_at}: „#{ERB::Util.html_escape(excerpt)}“"
  end
end
