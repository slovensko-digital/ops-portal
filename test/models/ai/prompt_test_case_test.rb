require "test_helper"
require "test_helpers/request_helper"

class Ai::PromptTestCaseTest < ActiveSupport::TestCase
  include RequestHelper

  setup do
    @gemini_url = %r{generativelanguage\.googleapis\.com/v1beta/models/gemini-2\.5-pro:generateContent}
  end

  teardown do
    WebMock.reset!
  end

  test "is the test case class of its prompt" do
    assert_instance_of Ai::PromptTestCases::GenerateChecks, ai_prompt_test_cases(:parking)
    assert_instance_of Ai::PromptTestCases::ModerateComments, ai_prompt_test_cases(:insult)
    assert_instance_of Ai::PromptTestCases::ModerateComments, ai_prompts(:moderatecomments).build_test_case
    assert_equal ai_prompts(:moderatecomments), ai_prompts(:moderatecomments).build_test_case(comment_text: "x").prompt
  end

  test "a prompt without a test case class has no test cases" do
    prompt = ai_prompts(:generatesuggestions)

    assert_not prompt.testable?
    assert_empty prompt.test_cases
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

    assert_empty test_cases.rename_expected!("insulting", "rude")
    assert_equal [ "insulting" ], ai_prompt_test_cases(:insult).reload.expected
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

  test "a moderation case sends the comment with its issue the way the moderation job does" do
    request_body = nil
    stub_request(:post, @gemini_url)
      .with { request_body = JSON.parse(it.body) }
      .to_return(body: file_fixture("webmock/gemini/moderate-comment-toxic.json").read, headers: { "Content-Type" => "application/json" })

    ai_prompt_test_cases(:insult).run(prompt: "prompt", model: "gemini-2.5-pro")

    assert_equal(
      { "issue_title" => "Výtlk na Hlavnej", "issue_description" => "Na ceste je hlboký výtlk.", "comment_text" => "Starosta je neschopný idiot." },
      JSON.parse(request_body.dig("contents", 0, "parts", 0, "text"))
    )
    assert_equal Ai::ModerateComments::RESPONSE_SCHEMA.deep_stringify_keys, request_body.dig("generationConfig", "responseSchema")
  end

  test "a moderation case not ok passes when the expected criteria are flagged, other criteria may be flagged too" do
    test_case = ai_prompt_test_cases(:insult)
    evaluation = { "insulting" => 0.9, "vulgar" => 0.6, "political" => 0.5, "overall_score" => 0.92 }

    assert test_case.send(:passed?, evaluation)

    test_case.expected = %w[insulting political]
    assert_not test_case.send(:passed?, evaluation), "0.5 is not above the flagged score"
    assert_equal %w[political], test_case.missing_criteria(evaluation)
  end

  test "an ok moderation case passes only when no criterion is flagged and the comment is not hidden" do
    test_case = ai_prompt_test_cases(:fair_criticism)

    assert test_case.ok?
    assert test_case.send(:passed?, { "insulting" => 0.5, "overall_score" => 0.5 })
    assert_not test_case.send(:passed?, { "insulting" => 0.8, "overall_score" => 0.5 })
    assert_not test_case.send(:passed?, { "insulting" => 0.1, "overall_score" => 0.95 })
  end

  test "an ok moderation case drops ticked criteria, a case that is not ok needs a known criterion" do
    test_case = ai_prompt_test_cases(:fair_criticism)

    test_case.update!(verdict: "ok", expected: %w[vulgar])
    assert_empty test_case.expected

    test_case.assign_attributes(verdict: "flagged", expected: [])
    assert_not test_case.valid?
    test_case.expected = %w[rude]
    assert_not test_case.valid?
    assert_includes test_case.errors[:expected].join, "rude"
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
