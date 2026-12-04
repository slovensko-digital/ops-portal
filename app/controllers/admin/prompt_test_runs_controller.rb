# "Spustiť všetky testy" in the prompt playground, see Admin::PromptsController. The cases run in the
# background (Ai::RunPromptTestsJob), the page polls show for their results.
class Admin::PromptTestRunsController < ApplicationController
  before_action :set_prompt

  def create
    run = Ai::PromptTestRun.start!(
      prompt: @prompt,
      # browsers send textarea newlines as CRLF in form data, the prompt box uses LF
      content: Ai::PromptCheck.expand(params.require(:prompt).gsub("\r\n", "\n"), Ai::PromptCheck.from_param(params[:checks])),
      model: params.require(:model)
    )

    render json: { url: admin_prompt_test_run_path(@prompt, run) }, status: :created
  end

  # The results the page does not have yet (delivered: the ids it has, comma separated), as turbo streams.
  def show
    run = Ai::PromptTestRun.where(prompt_name: @prompt.name).find(params[:id])
    run.give_up_if_stale!
    # before the results, so a result that finishes in between is sent in the next poll
    finished = run.finished?
    results = run.results.finished.where.not(id: params[:delivered].to_s.split(",")).includes(:test_run, :test_case)

    render json: { finished:, delivered: results.map(&:id), streams: results.map { result_stream(it) }.join }
  end

  private

  def set_prompt
    @prompt = Ai::Prompt.find_by!(name: params[:prompt_name])
  end

  def result_stream(result)
    turbo_stream.update(
      helpers.dom_id(result.test_case, :result),
      partial: "admin/prompt_test_cases/result",
      locals: { test_case: result.test_case, result: result.to_result }
    )
  end
end
