module Admin::PromptDraftsHelper
  # The draft as the playground shows it: who saved it and when, who changed it since the last publication.
  # The content only when asked, the page has it otherwise.
  def prompt_draft_state(draft, with_content: true)
    {
      lock_version: draft.lock_version,
      content: (draft.content if with_content),
      by_id: draft.updated_by_id,
      by: draft.updated_by&.name,
      at: (l(draft.saved_at, format: "%-d. %-m. %Y %H:%M") if draft.saved_at),
      editors: draft.editors.map { { id: it.id, name: it.name } }
    }.compact
  end
end
