# The history of the draft of a prompt in the prompt playground, see Admin::PromptsController.
class Admin::PromptSnapshotsController < ApplicationController
  before_action :set_prompt

  # Uložiť verziu: names the draft in the history. version: the draft version the admin saw.
  def create
    @prompt.save_version!(params.require(:note), by: (current_user if current_user.is_a?(User)), version: params.require(:version).to_i)

    redirect_to admin_prompt_path(@prompt), notice: "Verzia „#{params[:note]}“ je v histórii."
  rescue Ai::Prompt::DraftConflict
    redirect_to admin_prompt_path(@prompt), alert: "Verzia nie je uložená: koncept sa medzitým zmenil. Pozrite si ho a uložte verziu znova."
  end

  # With the version before it, to show what changed in it.
  def show
    snapshot = @prompt.snapshots.find(params[:id])

    render json: { id: snapshot.id, content: snapshot.content, previous_content: snapshot.previous&.content }
  end

  private

  def set_prompt
    @prompt = Ai::Prompt.find_by!(name: params[:prompt_name])
  end
end
