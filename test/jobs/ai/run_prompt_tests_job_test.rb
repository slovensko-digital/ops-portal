require "test_helper"

class Ai::RunPromptTestsJobTest < ActiveJob::TestCase
  setup do
    @gemini_url = %r{generativelanguage\.googleapis\.com/v1beta/models/gemini-2\.5-pro:generateContent}
    @run = Ai::PromptTestRun.start!(prompt: ai_prompts(:generatechecks), content: "edited prompt", model: "gemini-2.5-pro")
  end

  teardown do
    WebMock.reset!
  end

  test "runs every test case of the run with its prompt and model and saves the results" do
    request_prompts = []
    stub_request(:post, @gemini_url)
      .with { request_prompts << JSON.parse(it.body).dig("system_instruction", "parts", 0, "text") }
      .to_return(body: file_fixture("webmock/gemini/checks-parking.json").read, headers: { "Content-Type" => "application/json" })

    Ai::RunPromptTestsJob.perform_now(@run)

    assert @run.finished?
    assert_equal [ "edited prompt" ] * 2, request_prompts
    parking = result_of(:parking)
    assert_equal [ "Parkovanie" ], parking.test_case.returned_titles(parking.to_result.output)
    assert_equal [ 2000, 200, "gemini-2.5-pro" ], [ parking.input_tokens, parking.output_tokens, parking.to_result.model ]
    assert_equal [ "pass", "fail" ], [ :parking, :pothole ].map { result_of(it).then { |result| result.test_case.status(result.to_result) } }
  end

  test "saves a Gemini error as the result of the case" do
    stub_request(:post, @gemini_url).to_return(status: 503)

    Ai::RunPromptTestsJob.perform_now(@run)

    assert_equal "error", result_of(:parking).then { it.test_case.status(it.to_result) }
  end

  test "runs only the cases without a result, as on a retry" do
    result_of(:parking).update!(output: [], finished_at: Time.current)
    stub_request(:post, @gemini_url)
      .to_return(body: file_fixture("webmock/gemini/checks-parking.json").read, headers: { "Content-Type" => "application/json" })

    Ai::RunPromptTestsJob.perform_now(@run)

    assert_requested :post, @gemini_url, times: 1
    assert_equal [], result_of(:parking).output
  end

  test "reports an unexpected error and shows it on the case, so the page does not wait for it" do
    reported = []

    Ai::Prompt.stub(:replace_placeholders, ->(_prompt) { raise NoMethodError, "undefined method" }) do
      Rollbar.stub(:error, ->(error, **) { reported << error }) do
        Ai::RunPromptTestsJob.perform_now(@run)
      end
    end

    assert @run.finished?
    assert_equal [ NoMethodError ] * 2, reported.map(&:class)
    assert_equal "Interná chyba: undefined method", result_of(:parking).error
  end

  private

  def result_of(test_case)
    @run.results.find_by!(test_case: ai_prompt_test_cases(test_case))
  end
end
