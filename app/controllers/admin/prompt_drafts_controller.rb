# The draft of a prompt in the prompt playground: one per prompt, shared by all admins. The page saves it
# as the admin types (update) and polls it for other admins' changes and a newly published version (show).
class Admin::PromptDraftsController < ApplicationController
  before_action :set_prompt

  # version and published_id: the draft version and the live version the page has. Their content is sent
  # only when another one is there now.
  def show
    render json: draft_json(with_content: @prompt.draft_version != params[:version].to_i)
      .merge(published: published_json(with_content: @prompt.live_snapshot_id != params[:published_id].to_i))
  end

  # version: the draft version the page's edit is based on. 409 with the other admin's draft when they saved
  # it since. keep_overwritten: the admin keeps their edit in that conflict, the other draft goes to the history.
  def update
    @prompt.save_draft!(content_param, by: current_admin, version: params.require(:version).to_i,
                        keep_overwritten: params[:keep_overwritten] == "1")

    render json: draft_json.merge(streams: newest_snapshot_stream(params[:newest_snapshot_id]))
  rescue Ai::Prompt::DraftConflict
    render json: draft_json(with_content: true), status: :conflict
  end

  # The admin takes the other admin's draft in a conflict: their own edit, never saved, goes to the history.
  def set_aside
    Ai::PromptSnapshot.take(prompt_name: @prompt.name, content: content_param, reason: "conflict", author: current_admin)

    render json: { streams: newest_snapshot_stream(params[:newest_snapshot_id]) }
  end

  # snapshot_id: the version from the history put in the draft.
  def restore
    snapshot = @prompt.snapshots.find(params.require(:snapshot_id))
    @prompt.replace_draft!(snapshot.content, reason: "restore", by: current_admin)

    redirect_to admin_prompt_path(@prompt), notice: "Koncept je teraz verzia #{helpers.prompt_snapshot_label(snapshot)}. " \
      "Predošlý koncept je v histórii.#{" Produkcia ju začne posielať, až keď ju publikujete." if @prompt.draft_changed?}"
  end

  def discard
    @prompt.replace_draft!(@prompt.content, reason: "discard", by: current_admin)

    redirect_to admin_prompt_path(@prompt), notice: "Koncept je rovnaký ako publikovaná verzia. Zahodený koncept je v histórii."
  end

  private

  def set_prompt
    @prompt = Ai::Prompt.includes(:live_snapshot).find_by!(name: params[:prompt_name])
  end

  def current_admin
    current_user if current_user.is_a?(User)
  end

  # browsers send textarea newlines as CRLF in form data, the prompt box uses LF
  def content_param
    params.require(:content).gsub("\r\n", "\n")
  end

  def draft_json(with_content: false)
    { draft: helpers.prompt_draft_state(@prompt, with_content:) }
  end

  def published_json(with_content:)
    live = @prompt.live_snapshot
    { id: live.id, label: helpers.prompt_snapshot_publication(live), content: (live.content if with_content) }
  end

  # The snapshots taken since the newest one the page lists, to put at the top of the history.
  def newest_snapshot_stream(newest_id)
    newest = @prompt.snapshots.find_by(id: newest_id)
    taken = newest ? @prompt.snapshots.where("(created_at, id) > (?, ?)", newest.created_at, newest.id) : @prompt.snapshots.none
    return if taken.empty?

    turbo_stream.prepend("prompt_snapshots", partial: "admin/prompts/snapshot", collection: taken.includes(:author, :published_by),
                                             locals: { prompt: @prompt })
  end
end
