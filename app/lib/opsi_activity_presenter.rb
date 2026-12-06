# One activity of an issue as Opsi's API shows it (Api::V1::Opsi::IssuesController): who wrote it
# (only the kind of author and an id, never a name), when, the start of its text and its state, so
# the team can tell why a comment or an update is or is not on the portal. No emails or attachments.
class OpsiActivityPresenter
  TEXT_PREVIEW_LENGTH = 100

  # The activities of an issue, oldest first, with the names of the responsible subjects a referral
  # passed it to loaded at once.
  def self.for_issue(issue)
    objects = issue.activities.includes(:activity_object).order(:created_at, :id).filter_map(&:activity_object)
    subject_ids = objects.filter_map { |object| object.try(:responsible_subject_id) }.uniq
    subject_names = ResponsibleSubject.where(id: subject_ids).pluck(:id, :subject_name).to_h
    objects.map { |object| new(object, subject_names) }
  end

  attr_reader :object

  def initialize(object, subject_names)
    @object = object
    @subject_names = subject_names
  end

  def id
    object.activity_id
  end

  def kind
    name = object.class.name.demodulize.underscore
    legacy? ? "legacy_#{name}" : name
  end

  def created_at
    object.created_at
  end

  def edited_at
    object.try(:last_edited_at)
  end

  def author
    return if legacy?

    if object.try(:responsible_subject_author_id)
      { type: "responsible_subject", id: object.responsible_subject_author_id }
    elsif object.try(:agent_author_id)
      { type: "agent", id: object.agent_author_id }
    elsif (user_id = object.try(:user_author_id) || object.try(:author_id))
      { type: "user", id: user_id }
    end
  end

  # Legacy communications were internal (agents and responsible subjects): no text.
  def text
    return if legacy? || object.text.blank?

    object.text.squish.first(TEXT_PREVIEW_LENGTH)
  end

  def text_length
    legacy? ? nil : object.text.to_s.squish.length
  end

  def public
    object.respond_to?(:visible?) ? object.visible? : false
  end

  def hidden
    object.try(:hidden)
  end

  def auto_hidden
    object.respond_to?(:auto_hidden?) ? object.auto_hidden? : nil
  end

  def hidden_reason
    object.hidden_reason if object.respond_to?(:hidden_reason)
  end

  def triage_identifier
    object.try(:triage_external_id)
  end

  def verification_status
    object.verification_status if update?
  end

  def published
    object.published if update?
  end

  def resolves_issue
    object.resolves_issue if update?
  end

  def change_type
    object.change_type if object.is_a?(Issues::ResponsibleSubjectChange)
  end

  # Where a referral passed the issue: not an author, named like the issue's own responsible subject.
  def responsible_subject
    @subject_names[object.responsible_subject_id] if object.is_a?(Issues::ResponsibleSubjectChange)
  end

  private

  def legacy?
    object.class.module_parent == Legacy::Issues
  end

  def update?
    object.is_a?(Issues::Update)
  end
end
