# The prompt playground, Admin::AiPromptsController and the controllers under Admin::AiPrompts. Every helper is
# included in every view, so the names start with ai_prompt.
module Admin::AiPromptsHelper
  # The draft as the playground shows it: who saved it and when, who changed it since the last publication.
  # The content only when asked, the page has it otherwise.
  def ai_prompt_draft_state(draft, with_content: true)
    {
      lock_version: draft.lock_version,
      content: (draft.content if with_content),
      by_id: draft.updated_by_id,
      by: draft.updated_by&.name,
      at: (l(draft.saved_at, format: "%-d. %-m. %Y %H:%M") if draft.saved_at),
      editors: draft.editors.map { { id: it.id, name: it.name } }
    }.compact
  end

  # When it was saved and its name.
  def ai_prompt_version_label(version)
    [ l(version.created_at, format: "%-d. %-m. %Y %H:%M"), version.name ].compact.join(" · ")
  end

  # When the version was published, by whom and the note.
  def ai_prompt_publication_label(publication)
    [ l(publication.published_at, format: "%-d. %-m. %Y %H:%M"), publication.published_by&.name, publication.note ].compact_blank.join(" · ")
  end
end
