require "test_helper"

class Ai::PromptTestRunTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  test "starts with an unfinished result for each test case of the prompt and enqueues the job" do
    run = nil

    assert_enqueued_with(job: Ai::RunPromptTestsJob) do
      run = Ai::PromptTestRun.start!(prompt: ai_prompts(:generatechecks), content: "edited prompt", model: "gemini-2.5-pro")
    end

    assert_equal [ ai_prompts(:generatechecks), "edited prompt", "gemini-2.5-pro" ], [ run.prompt, run.content, run.model ]
    assert_equal ai_prompt_test_cases(:parking, :pothole).sort_by(&:id), run.results.map(&:test_case).sort_by(&:id)
    assert_not run.finished?
  end

  test "deletes the runs older than a day, with their results, when a new one starts" do
    old = Ai::PromptTestRun.start!(prompt: ai_prompts(:generatechecks), content: "old", model: "gemini-2.5-flash")
    recent = Ai::PromptTestRun.start!(prompt: ai_prompts(:generatechecks), content: "recent", model: "gemini-2.5-flash")
    old.update!(created_at: 25.hours.ago)

    Ai::PromptTestRun.start!(prompt: ai_prompts(:generatechecks), content: "new", model: "gemini-2.5-flash")

    assert_not Ai::PromptTestRun.exists?(old.id)
    assert_not Ai::PromptTestResult.exists?(test_run_id: old.id)
    assert Ai::PromptTestRun.exists?(recent.id)
  end

  test "rejects a model name that is not a plain model id" do
    assert_raises(ActiveRecord::RecordInvalid) do
      Ai::PromptTestRun.start!(prompt: ai_prompts(:generatechecks), content: "prompt", model: "../files")
    end
  end

  test "gives up the results still missing once the run is stale" do
    run = Ai::PromptTestRun.start!(prompt: ai_prompts(:generatechecks), content: "prompt", model: "gemini-2.5-flash")

    run.give_up_if_stale!
    assert_not run.finished?

    travel Ai::PromptTestRun::GIVE_UP_AFTER + 1.minute do
      run.give_up_if_stale!
    end

    assert run.finished?
    assert_equal [ "Test sa nedokončil." ] * 2, run.results.map { it.to_result.error }
  end
end
