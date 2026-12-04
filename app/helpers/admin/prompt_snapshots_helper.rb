module Admin::PromptSnapshotsHelper
  def prompt_snapshot_label(snapshot)
    [ l(snapshot.created_at, format: "%-d. %-m. %Y %H:%M"), snapshot.note ].compact.join(" · ")
  end

  def prompt_snapshot_publication(snapshot)
    [ l(snapshot.published_at, format: "%-d. %-m. %Y %H:%M"), snapshot.published_by&.name, snapshot.note ].compact_blank.join(" · ")
  end

  # The draft of the prompt as the playground shows it: who saved it and when, who changed it since the
  # last publish. The content only when asked, the page has it otherwise.
  def prompt_draft_state(prompt, with_content: true)
    {
      version: prompt.draft_version,
      content: (prompt.draft_content if with_content),
      by_id: prompt.draft_updated_by_id,
      by: prompt.draft_updated_by&.name,
      at: (l(prompt.draft_updated_at, format: "%-d. %-m. %Y %H:%M") if prompt.draft_updated_at),
      editors: prompt.draft_editors.map { { id: it.id, name: it.name } }
    }.compact
  end
end
