# The prompt playground: edits a prompt, runs its test cases against the edited version and a chosen
# Gemini model, keeps snapshots of the versions and publishes one as the live version production sends.
class Admin::PromptsController < ApplicationController
  layout "admin"

  SNAPSHOTS_SHOWN = 30

  before_action :set_prompt, only: [ :show, :publish ]

  def index
    redirect_to admin_prompt_path(Ai::Prompt::KINDS.keys.first)
  end

  def show
    @prompts = Ai::Prompt.in_playground_order
    @models = available_models
    @test_cases = @prompt.test_cases
    @snapshots = @prompt.snapshots.includes(:author, :published_by).limit(SNAPSHOTS_SHOWN)
  end

  def publish
    # browsers send textarea newlines as CRLF in form data, the prompt box uses LF
    content = params.require(:content).gsub("\r\n", "\n")
    checks = Ai::PromptCheck.from_param(params[:checks])
    @prompt.publish!(content, checks:, by: (current_user if current_user.is_a?(User)), note: params[:note], based_on: params.require(:based_on).to_i)

    redirect_to admin_prompt_path(@prompt), notice: "Prompt je publikovaný, produkcia ho posiela od teraz."
  rescue Ai::Prompt::StaleVersion
    # the edited prompt stays in the browser, the page shows it against the new published version
    redirect_to admin_prompt_path(@prompt), alert: "Prompt nie je publikovaný: medzitým niekto publikoval inú verziu. " \
      "Váš prompt zostal v poli, pozrite si rozdiel oproti novej publikovanej verzii a publikujte ho znova."
  rescue Ai::Prompt::InvalidChecks => e
    redirect_to admin_prompt_path(@prompt), alert: "Prompt nie je publikovaný: #{e.message}"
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
