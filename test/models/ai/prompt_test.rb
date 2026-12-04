require "test_helper"

class Ai::PromptTest < ActiveSupport::TestCase
  test "gets the live version of the prompt with the placeholders replaced" do
    ai_prompts(:generatesuggestions).then { it.publish!("Categories:\n{{ CATEGORIES_TABLE }}", by: users(:one), based_on: it.live_snapshot_id) }

    prompt = Ai::Prompt.get("generatesuggestions")

    assert_includes prompt, "| category | subcategory | subtype |"
    assert_equal "Categories:\n{{ CATEGORIES_TABLE }}", Ai::Prompt.raw("generatesuggestions")
    assert_raises(Ai::Prompt::PromptNotFoundException) { Ai::Prompt.get("unknown") }
  end

  test "publishes the content as a new snapshot and makes it the live version" do
    prompt = ai_prompts(:moderatecomments)

    freeze_time do
      snapshot = prompt.publish!("new prompt", by: users(:one), based_on: prompt.live_snapshot_id, note: "stricter")

      assert_equal snapshot, prompt.reload.live_snapshot
      assert_equal [ "new prompt", "published", "stricter", users(:one), users(:one), Time.current ],
                   [ snapshot.content, snapshot.reason, snapshot.note, snapshot.author, snapshot.published_by, snapshot.published_at ]
    end
    assert_equal "new prompt", Ai::Prompt.raw("moderatecomments")
  end

  test "publishes the latest snapshot when it holds the content instead of adding a copy" do
    prompt = ai_prompts(:moderatecomments)
    latest = Ai::PromptSnapshot.take(prompt_name: "moderatecomments", content: "tried prompt", reason: "manual", note: "v2")

    assert_no_difference -> { Ai::PromptSnapshot.count } do
      assert_equal latest, prompt.publish!("tried prompt", by: users(:one), based_on: prompt.live_snapshot_id)
    end
    assert_equal [ "v2", users(:one) ], [ latest.reload.note, latest.published_by ]
    assert_equal latest, prompt.reload.live_snapshot
  end

  test "does not publish over a version published since the edit started" do
    prompt = ai_prompts(:moderatecomments)
    edit_started_on = prompt.live_snapshot_id
    published_meanwhile = prompt.publish!("other admin's prompt", by: users(:two), based_on: edit_started_on)

    assert_no_difference -> { Ai::PromptSnapshot.count } do
      assert_raises(Ai::Prompt::StaleVersion) do
        prompt.publish!("my prompt", by: users(:one), based_on: edit_started_on)
      end
    end
    assert_equal published_meanwhile, prompt.reload.live_snapshot
  end

  test "the seeds publish every prompt the portal sends from the fixture files, once" do
    Ai::Prompt.delete_all

    assert_difference -> { Ai::Prompt.count }, Ai::Prompt::KINDS.size do
      load Rails.root.join("db/seeds/ai_prompts.rb")
    end
    assert_equal Rails.root.join("db/seeds/fixtures/ai_prompt_moderatecomments.md").read, Ai::Prompt.raw("moderatecomments")
    assert_equal Rails.root.join("db/seeds/fixtures/ai_prompt_generatechecks.md").read, Ai::Prompt.raw("generatechecks")

    assert_no_difference -> { Ai::PromptSnapshot.count } do
      load Rails.root.join("db/seeds/ai_prompts.rb")
    end
  end
end
