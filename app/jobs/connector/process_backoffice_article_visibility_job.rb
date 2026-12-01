class Connector::ProcessBackofficeArticleVisibilityJob < ApplicationJob
  def perform(tenant, ticket_id, article_id, zammad_api_client: Connector::BackofficeZammadEnvironment.client(tenant), triage_zammad_client: TriageZammadEnvironment.client)
    article = zammad_api_client.get_article(ticket_id, article_id)
    return unless article

    triage_article_id = tenant.activities.find_by(backoffice_external_id: article_id)&.triage_external_id

    if triage_article_id
      sync_visibility(triage_article_id, article.internal, triage_zammad_client)
    elsif article.internal == false && tenant.issues.exists?(backoffice_external_id: ticket_id)
      Connector::SendNewActivityToTriageFromBackofficeJob.perform_later(tenant, ticket_id, article_id)
    end
  end

  private

  def sync_visibility(triage_article_id, hidden, triage_zammad_client)
    comment = Issues::ResponsibleSubjectComment.find_by(triage_external_id: triage_article_id)
    return if comment&.hidden == hidden

    triage_zammad_client.update_article_internal!(triage_article_id, hidden)
  end
end
