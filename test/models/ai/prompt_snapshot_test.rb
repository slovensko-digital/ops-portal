require "test_helper"

class Ai::PromptSnapshotTest < ActiveSupport::TestCase
  test "takes a snapshot unless the latest one of the prompt has the same content" do
    first = Ai::PromptSnapshot.take(prompt: ai_prompts(:generatechecks), content: "prompt v1", reason: "manual", note: "", author: users(:one))

    assert_equal [ ai_prompts(:generatechecks), "manual", nil, users(:one) ], [ first.prompt, first.reason, first.note, first.author ]
    assert_nil Ai::PromptSnapshot.take(prompt: ai_prompts(:generatechecks), content: "prompt v1", reason: "restore")

    assert Ai::PromptSnapshot.take(prompt: ai_prompts(:generatechecks), content: "prompt v2", reason: "conflict")
    assert Ai::PromptSnapshot.take(prompt: ai_prompts(:generatechecks), content: "prompt v1", reason: "restore")
    assert Ai::PromptSnapshot.take(prompt: ai_prompts(:moderatecomments), content: "prompt v1", reason: "manual")
  end

  test "the previous snapshot is the one of the prompt taken before" do
    first = Ai::PromptSnapshot.take(prompt: ai_prompts(:generatechecks), content: "prompt v1", reason: "manual")
    Ai::PromptSnapshot.take(prompt: ai_prompts(:moderatecomments), content: "other prompt", reason: "manual")
    second = Ai::PromptSnapshot.take(prompt: ai_prompts(:generatechecks), content: "prompt v2", reason: "manual")

    assert_equal first, second.previous
    assert_equal ai_prompt_snapshots(:generatechecks_live), first.previous
    assert_nil ai_prompt_snapshots(:generatechecks_live).previous
  end

  test "rejects an unknown reason" do
    assert_raises(ActiveRecord::RecordInvalid) { Ai::PromptSnapshot.take(prompt: ai_prompts(:generatechecks), content: "prompt", reason: "other") }
  end
end
