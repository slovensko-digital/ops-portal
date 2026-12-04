require "test_helper"

class Ai::PromptTest < ActiveSupport::TestCase
  test "gets the live version of the prompt with the placeholders replaced" do
    ai_prompts(:generatesuggestions).then { it.publish!("Categories:\n{{ CATEGORIES_TABLE }}", by: users(:one), based_on: it.live_snapshot.id) }

    prompt = Ai::Prompt.get("generatesuggestions")

    assert_includes prompt, "| category | subcategory | subtype |"
    assert_equal "Categories:\n{{ CATEGORIES_TABLE }}", Ai::Prompt.raw("generatesuggestions")
    assert_raises(Ai::Prompt::PromptNotFoundException) { Ai::Prompt.get("unknown") }
  end

  test "publishes the content as a new snapshot and makes it the live version" do
    prompt = ai_prompts(:moderatecomments)

    freeze_time do
      snapshot = prompt.publish!("new prompt", by: users(:one), based_on: prompt.live_snapshot.id, note: "stricter")

      assert_equal snapshot, prompt.reload.live_snapshot
      assert_equal [ "new prompt", "published", "stricter", users(:one), users(:one), Time.current ],
                   [ snapshot.content, snapshot.reason, snapshot.note, snapshot.author, snapshot.published_by, snapshot.published_at ]
    end
    assert_equal "new prompt", Ai::Prompt.raw("moderatecomments")
  end

  test "publishes the latest snapshot when it holds the content instead of adding a copy" do
    prompt = ai_prompts(:moderatecomments)
    latest = Ai::PromptSnapshot.take(prompt: ai_prompts(:moderatecomments), content: "tried prompt", reason: "manual", note: "v2")

    assert_no_difference -> { Ai::PromptSnapshot.count } do
      assert_equal latest, prompt.publish!("tried prompt", by: users(:one), based_on: prompt.live_snapshot.id)
    end
    assert_equal [ "v2", users(:one) ], [ latest.reload.note, latest.published_by ]
    assert_equal latest, prompt.reload.live_snapshot
  end

  test "does not publish over a version published since the edit started" do
    prompt = ai_prompts(:moderatecomments)
    edit_started_on = prompt.live_snapshot.id
    published_meanwhile = prompt.publish!("other admin's prompt", by: users(:two), based_on: edit_started_on)

    assert_no_difference -> { Ai::PromptSnapshot.count } do
      assert_raises(Ai::Prompt::StaleVersion) do
        prompt.publish!("my prompt", by: users(:one), based_on: edit_started_on)
      end
    end
    assert_equal published_meanwhile, prompt.reload.live_snapshot
  end

  test "saves the draft and keeps who changed it since the last publish" do
    prompt = ai_prompts(:moderatecomments)

    freeze_time do
      prompt.save_draft!("draft v1", by: users(:one), version: 0)
      prompt.save_draft!("draft v2", by: users(:two), version: 1)

      assert_equal [ "draft v2", 2, users(:two), Time.current ], prompt.reload.then { [ it.draft_content, it.draft_version, it.draft_updated_by, it.draft_updated_at ] }
    end
    assert_equal [ users(:one), users(:two) ].sort, prompt.draft_editors.sort
    assert prompt.draft_changed?
    assert_equal "moderate comments prompt", Ai::Prompt.raw("moderatecomments")

    prompt.save_draft!("draft v2", by: users(:one), version: 2)
    assert_equal 2, prompt.reload.draft_version

    # back to the live version: nobody changed it
    prompt.save_draft!("moderate comments prompt", by: users(:one), version: 2)
    assert_equal [], prompt.reload.draft_editor_ids
    assert_not prompt.draft_changed?
  end

  test "refuses a draft save based on an older version, or keeps the overwritten draft in the history" do
    prompt = ai_prompts(:moderatecomments)
    prompt.save_draft!("their draft", by: users(:two), version: 0)

    assert_no_difference -> { Ai::PromptSnapshot.count } do
      assert_raises(Ai::Prompt::DraftConflict) { prompt.save_draft!("my draft", by: users(:one), version: 0) }
    end
    assert_equal "their draft", prompt.reload.draft_content
    # the same text as the other admin saved is no conflict
    assert_no_difference -> { prompt.reload.draft_version } do
      prompt.save_draft!("their draft", by: users(:one), version: 0)
    end

    prompt.save_draft!("my draft", by: users(:one), version: 1, keep_overwritten: true)

    assert_equal [ "my draft", 2 ], prompt.reload.then { [ it.draft_content, it.draft_version ] }
    assert_equal [ "their draft", "conflict", users(:two) ], prompt.snapshots.first.then { [ it.content, it.reason, it.author ] }
  end

  test "replaces the draft with a version from the history, the draft goes to the history first" do
    prompt = ai_prompts(:moderatecomments)
    older = Ai::PromptSnapshot.take(prompt: ai_prompts(:moderatecomments), content: "older prompt", reason: "manual", note: "v1")
    prompt.save_draft!("my draft", by: users(:two), version: 0)

    prompt.replace_draft!(older.content, reason: "restore", by: users(:one))

    assert_equal [ "older prompt", users(:one) ], prompt.reload.then { [ it.draft_content, it.draft_updated_by ] }
    assert_equal [ "my draft", "restore", users(:one) ], prompt.snapshots.first.then { [ it.content, it.reason, it.author ] }

    # discarding the changes: the live version is in the history already
    prompt.replace_draft!(prompt.content, reason: "discard", by: users(:one))
    assert_difference -> { Ai::PromptSnapshot.count }, 0 do
      prompt.replace_draft!(prompt.content, reason: "discard", by: users(:one))
    end
    assert_equal [ "older prompt", "discard" ], prompt.snapshots.first.then { [ it.content, it.reason ] }
    assert_not prompt.reload.draft_changed?
  end

  test "names the draft in the history, the newest snapshot when it holds the draft" do
    prompt = ai_prompts(:moderatecomments)
    prompt.save_draft!("my draft", by: users(:one), version: 0)

    named = prompt.save_version!("kratšie", by: users(:one), version: 1)

    assert_equal [ "my draft", "manual", "kratšie", users(:one) ], [ named.content, named.reason, named.note, named.author ]
    assert_no_difference -> { Ai::PromptSnapshot.count } do
      assert_equal named, prompt.save_version!("ešte kratšie", by: users(:one), version: 1)
    end
    assert_equal "ešte kratšie", named.reload.note
    assert_raises(Ai::Prompt::DraftConflict) { prompt.save_version!("stale", by: users(:one), version: 0) }

    # the published version keeps its note
    prompt.publish_draft!(by: users(:one), based_on: prompt.live_snapshot.id, version: 1, note: "publikované")
    assert_difference -> { Ai::PromptSnapshot.count } do
      prompt.save_version!("pomenované", by: users(:one), version: 1)
    end
    assert_equal "publikované", named.reload.note
  end

  test "publishes the draft the admin saw, and nobody has changed it since" do
    prompt = ai_prompts(:moderatecomments)
    prompt.save_draft!("my draft", by: users(:one), version: 0)
    prompt.save_draft!("our draft", by: users(:two), version: 1)

    assert_raises(Ai::Prompt::DraftConflict) { prompt.publish_draft!(by: users(:one), based_on: prompt.live_snapshot.id, version: 1) }
    assert_equal "moderate comments prompt", Ai::Prompt.raw("moderatecomments")

    snapshot = prompt.publish_draft!(by: users(:one), based_on: prompt.live_snapshot.id, version: 2, note: "spolu")

    assert_equal [ "our draft", "published", "spolu" ], [ snapshot.content, snapshot.reason, snapshot.note ]
    assert_equal "our draft", Ai::Prompt.raw("moderatecomments")
    assert_equal [ [], false ], prompt.reload.then { [ it.draft_editor_ids, it.draft_changed? ] }
  end

  test "the seeds publish every prompt the portal sends from the fixture files, once" do
    Ai::Prompt.delete_all

    assert_difference -> { Ai::Prompt.count }, Ai::Prompt::KINDS.size do
      load Rails.root.join("db/seeds/ai_prompts.rb")
    end
    assert_equal Rails.root.join("db/seeds/fixtures/ai_prompt_moderatecomments.md").read, Ai::Prompt.raw("moderatecomments")
    assert_equal Rails.root.join("db/seeds/fixtures/ai_prompt_generatechecks.md").read, Ai::Prompt.raw("generatechecks")
    assert_equal Ai::Prompt.raw("generatechecks"), Ai::Prompt.find_by!(name: "generatechecks").draft_content

    assert_no_difference -> { Ai::PromptSnapshot.count } do
      load Rails.root.join("db/seeds/ai_prompts.rb")
    end
  end
end
