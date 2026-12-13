require "test_helper"

class Ai::PromptTest < ActiveSupport::TestCase
  test "gets the live version of the prompt with the placeholders replaced" do
    publish(ai_prompts(:generatesuggestions), "Categories:\n{{ CATEGORIES_TABLE }}")

    prompt = Ai::Prompt.get("generatesuggestions")

    assert_includes prompt, "| category | subcategory | subtype |"
    assert_equal "Categories:\n{{ CATEGORIES_TABLE }}", Ai::Prompt.raw("generatesuggestions")
    assert_raises(Ai::Prompt::PromptNotFoundException) { Ai::Prompt.get("unknown") }
  end

  test "publishes the draft as a new version and makes it the live version" do
    prompt = ai_prompts(:moderatecomments)
    prompt.draft.save_typed!("new prompt", by: users(:one), lock_version: 0)

    freeze_time do
      publication = prompt.publish!(by: users(:one), published_version_id: prompt.live_version.id, draft_lock_version: 1, note: "stricter")

      assert_equal [ "stricter", users(:one), Time.current ], [ publication.note, publication.published_by, publication.published_at ]
      assert_equal [ "new prompt", "published", users(:one) ], publication.version.then { [ it.content, it.kind, it.author ] }
      assert_equal publication.version, prompt.reload.live_version
    end
    assert_equal "new prompt", Ai::Prompt.raw("moderatecomments")
    # nobody has changed the draft since, and publishing did not change it
    assert_equal [ [], 1, false ], prompt.draft.reload.then { [ it.editor_ids, it.lock_version, it.unpublished_changes? ] }
  end

  test "publishes the latest version when it holds the draft instead of adding a copy" do
    prompt = ai_prompts(:moderatecomments)
    prompt.draft.save_typed!("tried prompt", by: users(:one), lock_version: 0)
    named = prompt.draft.save_as_version!("v2", by: users(:one), lock_version: 1)

    assert_no_difference -> { Ai::PromptVersion.count } do
      prompt.publish!(by: users(:two), published_version_id: prompt.live_version.id, draft_lock_version: 1)
    end
    assert_equal named, prompt.reload.live_version
    assert_equal [ "named", "v2" ], named.reload.then { [ it.kind, it.name ] }
    assert_equal users(:two), named.last_publication.published_by
  end

  test "does not publish over a version published since the edit started" do
    prompt = ai_prompts(:moderatecomments)
    edit_started_on = prompt.live_version.id
    published_meanwhile = publish(prompt, "other admin's prompt", by: users(:two))
    prompt.draft.save_typed!("my prompt", by: users(:one), lock_version: prompt.draft.lock_version)

    assert_no_difference -> { Ai::PromptPublication.count } do
      assert_raises(Ai::Prompt::LiveVersionChanged) do
        prompt.publish!(by: users(:one), published_version_id: edit_started_on, draft_lock_version: prompt.draft.lock_version)
      end
    end
    assert_equal published_meanwhile.version, prompt.reload.live_version
  end

  test "publishes the draft the admin saw, and nobody has changed it since" do
    prompt = ai_prompts(:moderatecomments)
    prompt.draft.save_typed!("my draft", by: users(:one), lock_version: 0)
    prompt.draft.save_typed!("our draft", by: users(:two), lock_version: 1)

    assert_raises(ActiveRecord::StaleObjectError) do
      prompt.publish!(by: users(:one), published_version_id: prompt.live_version.id, draft_lock_version: 1)
    end
    assert_equal "moderate comments prompt", Ai::Prompt.raw("moderatecomments")

    prompt.publish!(by: users(:one), published_version_id: prompt.live_version.id, draft_lock_version: 2, note: "spolu")

    assert_equal "our draft", Ai::Prompt.raw("moderatecomments")
  end

  test "the seeds publish every prompt the portal sends from the fixture files, once" do
    Ai::Prompt.delete_all

    assert_difference -> { Ai::Prompt.count }, Ai::Prompt::DEFINITIONS.size do
      load Rails.root.join("db/seeds/ai_prompts.rb")
    end
    assert_equal Rails.root.join("db/seeds/fixtures/ai_prompt_moderatecomments.md").read, Ai::Prompt.raw("moderatecomments")
    assert_equal Rails.root.join("db/seeds/fixtures/ai_prompt_generatechecks.md").read, Ai::Prompt.raw("generatechecks")
    assert_equal Ai::Prompt.raw("generatechecks"), Ai::Prompt.find_by!(name: "generatechecks").draft.content
    assert_equal [ "imported", "Importované z db/seeds/fixtures" ],
                 Ai::Prompt.find_by!(name: "generatechecks").live_publication.then { [ it.version.kind, it.note ] }

    assert_no_difference -> { Ai::PromptVersion.count } do
      load Rails.root.join("db/seeds/ai_prompts.rb")
    end
  end

  private

  def publish(prompt, content, by: users(:one))
    prompt.draft.save_typed!(content, by:, lock_version: prompt.draft.lock_version)
    prompt.publish!(by:, published_version_id: prompt.live_version.id, draft_lock_version: prompt.draft.lock_version)
  end
end
