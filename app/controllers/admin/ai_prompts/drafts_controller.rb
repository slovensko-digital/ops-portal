# The draft of a prompt in the prompt playground (Ai::PromptDraft): one per prompt, shared by all admins.
# The page saves it as the admin types (update) and polls it for other admins' changes and a newly
# published version (show).
class Admin::AiPrompts::DraftsController < ApplicationController
  before_action :set_prompt

  # lock_version and published_version_id: the draft and the live version the page has. Their content is
  # sent only when another one is there now.
  def show
    render json: draft_json(with_content: @draft.lock_version != params[:lock_version].to_i)
      .merge(published: published_json(with_content: @prompt.live_version.id != params[:published_version_id].to_i))
  end

  # lock_version: the draft the page's edit is based on. 409 with the other admin's draft when they saved
  # it since. keep_overwritten: the admin keeps their edit in that conflict, the other draft is backed up.
  def update
    @draft.save_typed!(content_param, by: current_admin, lock_version: params.require(:lock_version).to_i,
                       keep_overwritten: params[:keep_overwritten] == "1")

    render json: draft_json.merge(streams: new_versions_stream(params[:newest_version_id]))
  rescue ActiveRecord::StaleObjectError
    render json: draft_json(with_content: true), status: :conflict
  end

  # The admin takes the other admin's draft in a conflict: their own edit, never saved, is backed up.
  def set_aside
    @prompt.versions.back_up!(content_param, cause: "conflict", author: current_admin)

    render json: { streams: new_versions_stream(params[:newest_version_id]) }
  end

  # version_id: the version put in the draft.
  def restore
    version = @prompt.versions.find(params.require(:version_id))
    @draft.replace!(version.content, cause: "restore", by: current_admin)

    redirect_to admin_ai_prompt_path(@prompt), notice: "Koncept je teraz verzia #{helpers.ai_prompt_version_label(version)}. " \
      "Predošlý koncept je v histórii.#{" Produkcia ju začne posielať, až keď ju publikujete." if @draft.unpublished_changes?}"
  end

  def discard
    @draft.replace!(@prompt.live_content, cause: "discard", by: current_admin)

    redirect_to admin_ai_prompt_path(@prompt), notice: "Koncept je rovnaký ako publikovaná verzia. Zahodený koncept je v histórii."
  end

  private

  def set_prompt
    @prompt = Ai::Prompt.find_by!(name: params[:ai_prompt_name])
    @draft = @prompt.draft
  end

  def current_admin
    current_user if current_user.is_a?(User)
  end

  # browsers send textarea newlines as CRLF in form data, the prompt box uses LF
  def content_param
    params.require(:content).gsub("\r\n", "\n")
  end

  def draft_json(with_content: false)
    { draft: helpers.ai_prompt_draft_state(@draft, with_content:) }
  end

  def published_json(with_content:)
    live = @prompt.live_publication
    { version_id: live.version_id, label: helpers.ai_prompt_publication_label(live), content: (live.version.content if with_content) }
  end

  # The versions saved since the newest one the page lists, to put at the top of the history.
  def new_versions_stream(newest_id)
    newest = @prompt.versions.find_by(id: newest_id)
    saved = newest ? @prompt.versions.where("(created_at, id) > (?, ?)", newest.created_at, newest.id) : @prompt.versions.none
    return if saved.empty?

    turbo_stream.prepend("prompt_versions", partial: "admin/ai_prompts/version", collection: saved.includes(:author, last_publication: :published_by),
                                            locals: { prompt: @prompt })
  end
end
