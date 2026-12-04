require "test_helper"

class Ai::PromptSnapshotTest < ActiveSupport::TestCase
  test "takes a snapshot unless the latest one of the prompt has the same content" do
    first = Ai::PromptSnapshot.take(prompt_name: "generatechecks", content: "prompt v1", reason: "manual", note: "", author: users(:one))

    assert_equal [ "generatechecks", "manual", nil, users(:one) ], [ first.prompt_name, first.reason, first.note, first.author ]
    assert_nil Ai::PromptSnapshot.take(prompt_name: "generatechecks", content: "prompt v1", reason: "auto")

    assert Ai::PromptSnapshot.take(prompt_name: "generatechecks", content: "prompt v2", reason: "auto")
    assert Ai::PromptSnapshot.take(prompt_name: "generatechecks", content: "prompt v1", reason: "revert")
    assert Ai::PromptSnapshot.take(prompt_name: "moderatecomments", content: "prompt v1", reason: "manual")
  end

  test "takes a snapshot when only the checks differ from the latest one" do
    check = { "title" => "Vrak", "info" => "", "more_info" => "", "action" => "confirm", "rules" => "Vrak vozidla." }
    Ai::PromptSnapshot.take(prompt_name: "generatechecks", content: "{{ CHECKS }}", checks: [ check ], reason: "manual")

    assert_nil Ai::PromptSnapshot.take(prompt_name: "generatechecks", content: "{{ CHECKS }}", checks: [ check ], reason: "auto")
    snapshot = Ai::PromptSnapshot.take(prompt_name: "generatechecks", content: "{{ CHECKS }}", checks: [ check.merge("action" => "back") ], reason: "auto")

    assert_equal "back", snapshot.reload.checks.first["action"]
  end

  test "keeps only the newest automatic snapshots that were never published" do
    manual = Ai::PromptSnapshot.take(prompt_name: "generatechecks", content: "manual", reason: "manual")
    oldest_auto = Ai::PromptSnapshot.take(prompt_name: "generatechecks", content: "auto 0", reason: "auto")
    published_auto = Ai::PromptSnapshot.take(prompt_name: "generatechecks", content: "auto published", reason: "auto")
    ai_prompts(:generatechecks).then { it.publish!("auto published", by: users(:one), based_on: it.live_snapshot_id) }

    Ai::PromptSnapshot::AUTO_KEEP.times { Ai::PromptSnapshot.take(prompt_name: "generatechecks", content: "auto #{it + 1}", reason: "auto") }

    assert_equal Ai::PromptSnapshot::AUTO_KEEP, Ai::PromptSnapshot.where(reason: "auto", published_at: nil).count
    assert_not Ai::PromptSnapshot.exists?(oldest_auto.id)
    assert Ai::PromptSnapshot.exists?(manual.id)
    assert Ai::PromptSnapshot.exists?(published_auto.id)
  end

  test "rejects an unknown reason" do
    assert_raises(ActiveRecord::RecordInvalid) { Ai::PromptSnapshot.take(prompt_name: "generatechecks", content: "prompt", reason: "other") }
  end
end
