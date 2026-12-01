class Triage::UpdatePortalActivityFromTriageJob < ApplicationJob
  def perform(ticket_id, article_id, triage_zammad_client: TriageZammadEnvironment.client, webhook_client: WebhookClient)
    activity_object = Issues::Comment.find_by(triage_external_id: article_id.to_i) || Issues::Update.find_by(triage_external_id: article_id.to_i)
    # perform, not perform_now: its retry would enqueue the job with the client, which can't be serialized, and
    # hide the real error. This job retries with serializable arguments instead.
    return ::Triage::CreateNewPortalActivityFromTriageJob.new.perform(ticket_id, article_id, triage_zammad_client: triage_zammad_client) unless activity_object

    _ticket, article = triage_zammad_client.find_article(ticket_id, article_id)
    return Rails.logger.info("Article ticket_id: #{ticket_id}, article_id: #{article_id} not found") unless article

    hidden = article.internal
    return if activity_object.hidden == hidden

    responsible_subject_comment = activity_object.is_a?(Issues::ResponsibleSubjectComment)
    # before saving hidden: a retry after a failed Triage call stops at the check above otherwise
    sync_issue_state(activity_object, hidden, triage_zammad_client) if responsible_subject_comment
    clients = responsible_subject_comment ? clients_to_notify(activity_object, article, triage_zammad_client) : []

    # the webhook is enqueued with hidden, so the Connector never sees an event the portal hasn't stored yet
    ActiveRecord::Base.transaction do
      activity_object.update!(hidden: hidden)
      clients.each do |client|
        webhook_client.new(client).activity_visibility_changed(activity_object.issue.triage_external_id, activity_object.triage_external_id, hidden: hidden)
      end
    end
    # hidden is part of the visible set, so the counters have to follow it
    # even though the activity itself did not change.
    activity_object.issue.reset_counters
  end

  private

  def clients_to_notify(comment, article, triage_zammad_client)
    responsible_subject = comment.issue.responsible_subject
    return [] unless responsible_subject&.pro?
    # the portal's own changes come from Backoffice, which already has them
    return [] if article.updated_by_id == triage_zammad_client.current_user_id

    responsible_subject.clients.to_a
  end

  def sync_issue_state(comment, hidden, triage_zammad_client)
    issue = comment.issue
    ticket_id = issue.resolution_external_id || issue.triage_external_id
    current_state = triage_zammad_client.ticket_ops_state(ticket_id)

    new_state = hidden ? state_after_hiding(issue, comment, current_state) : state_after_showing(current_state)
    return unless new_state

    triage_zammad_client.update_ticket!(ticket_id, { "ops_state" => new_state })
  end

  def state_after_showing(current_state)
    "in_progress" if current_state == "sent_to_responsible"
  end

  def state_after_hiding(issue, comment, current_state)
    return unless current_state == "in_progress"
    return if other_visible_responsible_subject_comment?(issue, comment)

    "sent_to_responsible"
  end

  def other_visible_responsible_subject_comment?(issue, comment)
    issue.comments
      .where(type: Issues::ResponsibleSubjectComment.name, hidden: false)
      .where.not(id: comment.id)
      .exists?
  end
end
