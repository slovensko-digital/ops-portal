# Test cases of a prompt in the prompt playground, see Admin::PromptsController.
class Admin::PromptTestCasesController < ApplicationController
  before_action :set_prompt
  before_action :set_test_case, only: [ :edit, :update, :destroy, :run ]

  def new
    @test_case = @prompt.test_case_class.new
  end

  def create
    @test_case = @prompt.test_case_class.new(test_case_params)

    if @test_case.save
      render turbo_stream: turbo_stream.append("test_cases", partial: "test_case", locals: { test_case: @test_case })
    else
      render :new, status: :unprocessable_content
    end
  end

  def edit
  end

  def update
    if @test_case.update(test_case_params)
      render turbo_stream: turbo_stream.replace(@test_case, partial: "test_case", locals: { test_case: @test_case })
    else
      render :edit, status: :unprocessable_content
    end
  end

  def destroy
    @test_case.destroy!

    render turbo_stream: turbo_stream.remove(@test_case)
  end

  def run
    # browsers send textarea newlines as CRLF in form data, the prompt box uses LF
    result = @test_case.run(prompt: params.require(:prompt).gsub("\r\n", "\n"), model: params.require(:model))

    render turbo_stream: turbo_stream.update(
      helpers.dom_id(@test_case, :result),
      partial: "result",
      locals: { test_case: @test_case, result: }
    )
  end

  # A check renamed in the checks view of the prompt, renamed in the cases that expect it too.
  def rename_expected
    from, to = params.require([ :from, :to ])
    test_cases = @prompt.test_case_class.rename_expected!(from, to)

    render turbo_stream: test_cases.map { turbo_stream.replace(it, partial: "test_case", locals: { test_case: it }) }
  end

  private

  def set_prompt
    @prompt = Ai::Prompt.includes(:live_snapshot).find_by!(name: params[:prompt_name])
  end

  def set_test_case
    @test_case = @prompt.test_cases.find(params[:id])
  end

  def test_case_params
    params.require(:ai_prompt_test_case).permit(:name, *@prompt.test_case_class.form_attributes).tap do |permitted|
      # an empty file field keeps the photos the case has
      permitted.delete(:photos) if permitted[:photos].blank?
    end
  end
end
