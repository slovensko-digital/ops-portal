class Triage::UpdatePortalActivityFromTriageJob < ApplicationJob
  def perform(ticket_id, article_id, triage_zammad_client: TriageZammadEnvironment.client, webhook_client: WebhookClient)
    activity_object = Issues::Comment.find_by(triage_external_id: article_id.to_i) || Issues::Update.find_by(triage_external_id: article_id.to_i)
    # perform, not perform_now: its retry would enqueue the job with the client, which can't be serialized, and
    # hide the real error. This job retries with serializable arguments instead.
    return ::Triage::CreateNewPortalActivityFromTriageJob.new.perform(ticket_id, article_id, triage_zammad_client: triage_zammad_client) unless activity_object

    _ticket, article = triage_zammad_client.find_article(ticket_id, article_id)
    return Rails.logger.info("Article ticket_id: #{ticket_id}, article_id: #{article_id} not found") unless article

    return if activity_object.hidden == article.internal

    activity_object.update!(hidden: article.internal)
    # hidden is part of the visible set, so the counters have to follow it
    # even though the activity itself did not change.
    activity_object.issue.reset_counters

    return unless activity_object.is_a?(Issues::ResponsibleSubjectComment)

    sync_issue_state(activity_object, triage_zammad_client)
    notify_clients(activity_object, webhook_client)
  end

  private

  def notify_clients(comment, webhook_client)
    issue = comment.issue
    responsible_subject = issue.responsible_subject
    return unless responsible_subject&.pro?

    responsible_subject.clients.each do |client|
      webhook_client.new(client).activity_visibility_changed(issue.triage_external_id, comment.triage_external_id, hidden: comment.hidden)
    end
  end

  def sync_issue_state(comment, triage_zammad_client)
    issue = comment.issue
    ticket_id = issue.resolution_external_id || issue.triage_external_id
    current_state = triage_zammad_client.ticket_ops_state(ticket_id)

    new_state = comment.hidden ? state_after_hiding(issue, comment, current_state) : state_after_showing(current_state)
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
