module Admin::PromptSnapshotsHelper
  def prompt_snapshot_label(snapshot)
    [ l(snapshot.created_at, format: "%-d. %-m. %Y %H:%M"), snapshot.note ].compact.join(" · ")
  end

  def prompt_snapshot_publication(snapshot)
    [ l(snapshot.published_at, format: "%-d. %-m. %Y %H:%M"), snapshot.published_by&.name, snapshot.note ].compact_blank.join(" · ")
  end
end
