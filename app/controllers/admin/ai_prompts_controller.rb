# The prompt playground: edits the shared draft of a prompt, lists the versions of the prompt and
# publishes the draft as the live version production sends. The draft is saved and polled by
# Admin::AiPrompts::DraftsController, the versions are saved by Admin::AiPrompts::VersionsController.
class Admin::AiPromptsController < ApplicationController
  layout "admin"

  VERSIONS_SHOWN = 30

  before_action :set_prompt, only: [ :show, :publish ]

  def index
    redirect_to admin_ai_prompt_path(Ai::Prompt::DEFINITIONS.keys.first)
  end

  def show
    @prompts = Ai::Prompt.in_playground_order
    @versions = @prompt.versions.includes(:author, last_publication: :published_by).limit(VERSIONS_SHOWN)
  end

  # Publishes the draft. published_version_id: the live version the page showed, lock_version: the draft it showed.
  def publish
    @prompt.publish!(by: (current_user if current_user.is_a?(User)), published_version_id: params.require(:published_version_id).to_i,
                     draft_lock_version: params.require(:lock_version).to_i, note: params[:note])

    redirect_to admin_ai_prompt_path(@prompt), notice: "Koncept je publikovaný, produkcia ho posiela od teraz."
  rescue Ai::Prompt::LiveVersionChanged
    # the draft stays as it is, the page shows it against the new published version
    redirect_to admin_ai_prompt_path(@prompt), alert: "Koncept nie je publikovaný: medzitým niekto publikoval inú verziu. " \
      "Pozrite si rozdiel konceptu oproti novej publikovanej verzii a publikujte ho znova."
  rescue ActiveRecord::StaleObjectError
    redirect_to admin_ai_prompt_path(@prompt), alert: "Koncept nie je publikovaný: medzitým ho niekto zmenil. " \
      "Pozrite si rozdiel oproti publikovanej verzii a publikujte ho znova."
  end

  private

  def set_prompt
    @prompt = Ai::Prompt.find_by!(name: params[:name])
  end
end
