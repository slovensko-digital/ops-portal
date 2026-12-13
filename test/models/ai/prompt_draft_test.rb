require "test_helper"

class Ai::PromptDraftTest < ActiveSupport::TestCase
  setup do
    @draft = ai_prompt_drafts(:moderatecomments)
  end

  test "saves the draft as typed and keeps who changed it since the last publication" do
    assert_nil @draft.saved_at

    freeze_time do
      @draft.save_typed!("draft v1", by: users(:one), lock_version: 0)
      @draft.save_typed!("draft v2", by: users(:two), lock_version: 1)

      assert_equal [ "draft v2", 2, users(:two), Time.current ], @draft.reload.then { [ it.content, it.lock_version, it.updated_by, it.saved_at ] }
    end
    assert_equal [ users(:one), users(:two) ].sort, @draft.editors.sort
    assert @draft.unpublished_changes?
    assert_equal "moderate comments prompt", Ai::Prompt.raw("moderatecomments")

    # the same text is no change
    @draft.save_typed!("draft v2", by: users(:one), lock_version: 2)
    assert_equal 2, @draft.reload.lock_version

    # back to the live version: nobody changed it
    @draft.save_typed!("moderate comments prompt", by: users(:one), lock_version: 2)
    assert_equal [], @draft.reload.editor_ids
    assert_not @draft.unpublished_changes?
  end

  test "refuses a save based on an older draft, or backs up the overwritten draft" do
    @draft.save_typed!("their draft", by: users(:two), lock_version: 0)

    assert_no_difference -> { Ai::PromptVersion.count } do
      assert_raises(ActiveRecord::StaleObjectError) { @draft.save_typed!("my draft", by: users(:one), lock_version: 0) }
    end
    assert_equal "their draft", @draft.reload.content
    # the same text as the other admin saved is no conflict
    assert_no_difference -> { @draft.reload.lock_version } do
      @draft.save_typed!("their draft", by: users(:one), lock_version: 0)
    end

    @draft.save_typed!("my draft", by: users(:one), lock_version: 1, keep_overwritten: true)

    assert_equal [ "my draft", 2 ], @draft.reload.then { [ it.content, it.lock_version ] }
    assert_equal [ "their draft", "backup", "conflict", users(:two) ],
                 @draft.prompt.versions.first.then { [ it.content, it.kind, it.cause, it.author ] }
  end

  test "replaces the draft with a version, the draft is backed up first" do
    prompt = @draft.prompt
    older = prompt.versions.create!(content: "older prompt", kind: "named", name: "v1")
    @draft.save_typed!("my draft", by: users(:two), lock_version: 0)

    @draft.replace!(older.content, cause: "restore", by: users(:one))

    assert_equal [ "older prompt", users(:one) ], @draft.reload.then { [ it.content, it.updated_by ] }
    assert_equal [ "my draft", "backup", "restore", users(:one) ], prompt.versions.first.then { [ it.content, it.kind, it.cause, it.author ] }

    # discarding the changes: the live version is a version already
    @draft.replace!(prompt.live_content, cause: "discard", by: users(:one))
    assert_no_difference -> { Ai::PromptVersion.count } do
      @draft.replace!(prompt.live_content, cause: "discard", by: users(:one))
    end
    assert_equal [ "older prompt", "discard" ], prompt.versions.first.then { [ it.content, it.cause ] }
    assert_not @draft.reload.unpublished_changes?
  end

  test "saves the draft the admin saw as a named version" do
    @draft.save_typed!("my draft", by: users(:one), lock_version: 0)

    named = @draft.save_as_version!("kratšie", by: users(:one), lock_version: 1)

    assert_equal [ "my draft", "named", "kratšie", users(:one) ], [ named.content, named.kind, named.name, named.author ]
    assert_raises(ActiveRecord::StaleObjectError) { @draft.save_as_version!("stale", by: users(:one), lock_version: 0) }
  end
end
