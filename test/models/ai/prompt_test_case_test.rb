require "test_helper"
require "test_helpers/request_helper"

class Ai::PromptTestCaseTest < ActiveSupport::TestCase
  include RequestHelper

  setup do
    @gemini_url = %r{generativelanguage\.googleapis\.com/v1beta/models/gemini-2\.5-pro:generateContent}
    stub_request(:get, Ai::GeminiPrice::SOURCE_URL).to_return(body: file_fixture("webmock/litellm/model_prices.json").read)
  end

  teardown do
    WebMock.reset!
  end

  test "is the test case class of its prompt" do
    assert_instance_of Ai::PromptTestCases::GenerateChecks, ai_prompt_test_cases(:parking)
    assert_instance_of Ai::PromptTestCases::GenerateChecks, ai_prompts(:generatechecks).build_test_case
    assert_equal ai_prompts(:generatechecks), ai_prompts(:generatechecks).build_test_case(title: "x").prompt
  end

  test "a prompt without a test case class has no test cases" do
    [ ai_prompts(:generatesuggestions), ai_prompts(:moderatecomments) ].each do |prompt|
      assert_not prompt.testable?
      assert_empty prompt.test_cases
    end
  end

  test "splits expected values given one per line and drops blanks and duplicates" do
    test_case = Ai::PromptTestCases::GenerateChecks.new(expected: [ "Parkovanie", "", "Vrak\r\n Parkovanie \n" ])

    assert_equal %w[Parkovanie Vrak], test_case.expected
  end

  test "renames an expected check in the cases of its prompt that expect it, without a duplicate" do
    test_cases = ai_prompts(:generatechecks).test_cases
    both = test_cases.create!(type: Ai::PromptTestCases::GenerateChecks.sti_name, name: "Vrak na parkovisku", title: "x", description: "x",
                              expected: %w[Vrak Parkovanie])

    renamed = test_cases.rename_expected!("Parkovanie", "Nesprávne parkovanie")

    assert_equal [ ai_prompt_test_cases(:parking), both ], renamed
    assert_equal [ "Nesprávne parkovanie" ], ai_prompt_test_cases(:parking).reload.expected
    assert_equal [ "Vrak", "Nesprávne parkovanie" ], both.reload.expected
    assert_empty ai_prompt_test_cases(:pothole).reload.expected

    test_cases.rename_expected!("Vrak", "Nesprávne parkovanie")
    assert_equal [ "Nesprávne parkovanie" ], both.reload.expected

    assert_empty test_cases.rename_expected!("Rozkopávka", "Výkop")
  end

  test "runs the checks case with the given prompt and model and passes when the returned checks match" do
    request_body = nil
    stub_request(:post, @gemini_url)
      .with { request_body = JSON.parse(it.body) }
      .to_return(body: file_fixture("webmock/gemini/checks-parking.json").read, headers: { "Content-Type" => "application/json" })
    test_case = ai_prompt_test_cases(:parking)

    result = test_case.run(prompt: "edited prompt", model: "gemini-2.5-pro")

    assert_equal "pass", test_case.status(result)
    assert_equal "gemini-2.5-pro", result.model
    assert_in_delta (2000 * 1.25 + 200 * 10.0) / 1_000_000, result.cost
    assert_equal "edited prompt", request_body.dig("system_instruction", "parts", 0, "text")
    assert_equal(
      { "title" => "Auto na chodníku", "description" => "Pred domom už týždeň parkuje auto na chodníku.", "address" => "Banská Bystrica, Hlavná 1" },
      JSON.parse(request_body.dig("contents", 0, "parts", 0, "text"))
    )
  end

  test "replaces the categories placeholder in the edited prompt like production does" do
    request_body = nil
    stub_request(:post, @gemini_url)
      .with { request_body = JSON.parse(it.body) }
      .to_return(body: file_fixture("webmock/gemini/checks-empty.json").read, headers: { "Content-Type" => "application/json" })

    ai_prompt_test_cases(:pothole).run(prompt: "Categories:\n{{ CATEGORIES_TABLE }}", model: "gemini-2.5-pro")

    assert_includes request_body.dig("system_instruction", "parts", 0, "text"), "| category | subcategory | subtype |"
  end

  test "fails a checks case and lists missing and unexpected checks when they differ from the expected ones" do
    stub_json_request(:post, @gemini_url, response: "webmock/gemini/checks-parking.json")
    test_case = ai_prompt_test_cases(:pothole)
    test_case.expected = %w[Vrak]

    result = test_case.run(prompt: "prompt", model: "gemini-2.5-pro")

    assert_equal "fail", test_case.status(result)
    assert_equal %w[Vrak], test_case.missing_titles(result.output)
    assert_equal %w[Parkovanie], test_case.unexpected_titles(result.output)
  end

  test "returns the error instead of raising when Gemini fails" do
    stub_request(:post, @gemini_url).to_return(status: 400, body: "API key not valid")
    test_case = ai_prompt_test_cases(:pothole)

    result = test_case.run(prompt: "prompt", model: "gemini-2.5-pro")

    assert_equal "Gemini API returned status 400", result.error
    assert_equal "error", test_case.status(result)
  end

  test "the error says why Google refused, e.g. a model it no longer serves" do
    message = "This model models/gemini-2.5-pro is no longer available to new users. Please update your code to use models/gemini-3.5-flash-lite."
    stub_request(:post, @gemini_url).to_return(
      status: 404, body: { error: { code: 404, message:, status: "NOT_FOUND" } }.to_json, headers: { "Content-Type" => "application/json" }
    )

    result = ai_prompt_test_cases(:pothole).run(prompt: "prompt", model: "gemini-2.5-pro")

    assert_equal "Gemini API returned status 404: #{message}", result.error
  end

  test "the seeded test cases expect only checks from the generatechecks prompt" do
    titles = Rails.root.join("db/seeds/fixtures/ai_prompt_generatechecks.md").read.scan(/^Title:[ \t]*(.+?)[ \t]*$/).flatten

    assert_difference -> { Ai::PromptTestCases::GenerateChecks.count }, 24 do
      load Rails.root.join("db/seeds/ai_prompt_test_cases.rb")
    end
    assert_empty Ai::PromptTestCases::GenerateChecks.pluck(:expected).flatten - titles

    assert_no_difference -> { Ai::PromptTestCase.count } do
      load Rails.root.join("db/seeds/ai_prompt_test_cases.rb")
    end
  end
end
