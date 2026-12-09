module Admin::PromptVersionsHelper
  # When it was saved and its name.
  def prompt_version_label(version)
    [ l(version.created_at, format: "%-d. %-m. %Y %H:%M"), version.name ].compact.join(" · ")
  end

  # When the version was published, by whom and the note.
  def prompt_publication_label(publication)
    [ l(publication.published_at, format: "%-d. %-m. %Y %H:%M"), publication.published_by&.name, publication.note ].compact_blank.join(" · ")
  end
end
