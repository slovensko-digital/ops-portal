class Issues::ModerateCommentJob < ApplicationJob
  queue_as :default

  def self.hide?(evaluation)
    Ai::CommentModeration.hide?(evaluation)
  end

  def perform(comment)
    return if comment.text.blank? || comment.ai_evaluation.present?

    evaluation = llm_evaluate_comment(comment)
    return unless evaluation.is_a?(Hash)

    comment.ai_evaluation = evaluation

    # hidden is shared with triage: the comment syncs as an internal
    # article and an agent can unhide it by making the article public
    comment.hidden = true if self.class.hide?(evaluation)

    comment.save!
  rescue StandardError => e
    # moderation is best effort, a failure leaves the comment visible and is not retried.
    # Rescued here, not with discard_on, so it holds when the job is run with new.perform too.
    Rollbar.error(e)
  end

  private

  def llm_evaluate_comment(comment)
    Ai::CommentModeration.generate(
      issue_title: comment.issue.title,
      issue_description: comment.issue.description,
      comment_text: comment.text
    )
  end
end
