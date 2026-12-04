# Snapshots of the prompt edited in the prompt playground, see Admin::PromptsController.
class Admin::PromptSnapshotsController < ApplicationController
  before_action :set_prompt

  def create
    reason = params.require(:reason)
    return head :unprocessable_content unless Ai::PromptSnapshot::TAKEN_REASONS.include?(reason)

    snapshot = Ai::PromptSnapshot.take(
      prompt_name: @prompt.name,
      # browsers send textarea newlines as CRLF in form data, the prompt box uses LF
      content: params.require(:content).gsub("\r\n", "\n"),
      checks: Ai::PromptCheck.from_param(params[:checks]),
      reason:,
      note: params[:note],
      author: (current_user if current_user.is_a?(User))
    )
    return head :no_content unless snapshot

    render turbo_stream: turbo_stream.prepend("prompt_snapshots", partial: "admin/prompts/snapshot", locals: { snapshot:, prompt: @prompt })
  end

  def show
    snapshot = @prompt.snapshots.find(params[:id])

    render json: { content: snapshot.content, checks: snapshot.checks, label: helpers.prompt_snapshot_label(snapshot) }
  end

  private

  def set_prompt
    @prompt = Ai::Prompt.find_by!(name: params[:prompt_name])
  end
end
