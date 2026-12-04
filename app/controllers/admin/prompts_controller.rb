# The prompt playground: edits the shared draft of a prompt, runs its test cases (a prompt that has them,
# Ai::Prompt#testable?) against the draft and a chosen Gemini model, keeps the history of the draft and
# publishes the draft as the live version production sends. The draft is saved and polled by
# Admin::PromptDraftsController.
class Admin::PromptsController < ApplicationController
  layout "admin"

  SNAPSHOTS_SHOWN = 30

  before_action :set_prompt, only: [ :show, :publish ]

  def index
    redirect_to admin_prompt_path(Ai::Prompt::KINDS.keys.first)
  end

  def show
    @prompts = Ai::Prompt.in_playground_order
    # the models a test runs on, only a prompt with test cases asks Gemini for them
    @models = available_models if @prompt.testable?
    @test_cases = @prompt.test_cases
    @snapshots = @prompt.snapshots.includes(:author, :published_by).limit(SNAPSHOTS_SHOWN)
    # the pages a check of generatechecks may link to as More Info, the picker offers those about a kind of issue
    @cms_pages = Cms::Page.in_root.order(:title).pluck(:title, :slug).map { |title, slug| { title:, path: "/#{slug}" } } if @prompt.checks_editor?
  end

  # Publishes the draft. based_on: the live version the page showed, version: the draft version it showed.
  def publish
    @prompt.publish_draft!(by: (current_user if current_user.is_a?(User)), based_on: params.require(:based_on).to_i,
                           version: params.require(:version).to_i, note: params[:note])

    redirect_to admin_prompt_path(@prompt), notice: "Koncept je publikovaný, produkcia ho posiela od teraz."
  rescue Ai::Prompt::StaleVersion
    # the draft stays as it is, the page shows it against the new published version
    redirect_to admin_prompt_path(@prompt), alert: "Koncept nie je publikovaný: medzitým niekto publikoval inú verziu. " \
      "Pozrite si rozdiel konceptu oproti novej publikovanej verzii a publikujte ho znova."
  rescue Ai::Prompt::DraftConflict
    redirect_to admin_prompt_path(@prompt), alert: "Koncept nie je publikovaný: medzitým ho niekto zmenil. " \
      "Pozrite si rozdiel oproti publikovanej verzii a publikujte ho znova."
  end

  private

  def set_prompt
    @prompt = Ai::Prompt.includes(:live_snapshot).find_by!(name: params[:name])
  end

  def available_models
    Rails.cache.fetch("gemini/models", expires_in: 1.hour) { Gemini.models }
  rescue Gemini::Error, Faraday::Error => e
    Rails.logger.warn("Gemini model list unavailable: #{e.message}")
    [ Gemini::DEFAULT_MODEL ]
  end
end
