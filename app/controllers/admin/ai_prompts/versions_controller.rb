# The versions of a prompt in the prompt playground (Ai::PromptVersion), see Admin::AiPromptsController.
class Admin::AiPrompts::VersionsController < ApplicationController
  before_action :set_prompt

  # Uložiť verziu: saves the draft as a named version. lock_version: the draft the admin saw.
  def create
    @prompt.draft.save_as_version!(params.require(:name), by: (current_user if current_user.is_a?(User)),
                                                          lock_version: params.require(:lock_version).to_i)

    redirect_to admin_ai_prompt_path(@prompt), notice: "Verzia „#{params[:name]}“ je v histórii."
  rescue ActiveRecord::StaleObjectError
    redirect_to admin_ai_prompt_path(@prompt), alert: "Verzia nie je uložená: koncept sa medzitým zmenil. Pozrite si ho a uložte verziu znova."
  end

  # With the version before it, to show what changed in it.
  def show
    version = @prompt.versions.find(params[:id])

    render json: { id: version.id, content: version.content, previous_content: version.previous&.content }
  end

  private

  def set_prompt
    @prompt = Ai::Prompt.find_by!(name: params[:ai_prompt_name])
  end
end
