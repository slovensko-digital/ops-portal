require "test_helper"

class Ai::PromptVersionTest < ActiveSupport::TestCase
  test "backs up the content unless the latest version of the prompt holds it" do
    versions = ai_prompts(:generatechecks).versions
    first = versions.back_up!("prompt v1", cause: "conflict", author: users(:one))

    assert_equal [ ai_prompts(:generatechecks), "backup", "conflict", users(:one) ], [ first.prompt, first.kind, first.cause, first.author ]
    assert_nil versions.back_up!("prompt v1", cause: "restore")

    assert versions.back_up!("prompt v2", cause: "restore")
    assert versions.back_up!("prompt v1", cause: "restore")
    assert ai_prompts(:moderatecomments).versions.back_up!("prompt v1", cause: "discard")
  end

  test "the previous version is the one of the prompt saved before" do
    first = ai_prompts(:generatechecks).versions.back_up!("prompt v1", cause: "restore")
    ai_prompts(:moderatecomments).versions.back_up!("other prompt", cause: "restore")
    second = ai_prompts(:generatechecks).versions.back_up!("prompt v2", cause: "restore")

    assert_equal first, second.previous
    assert_equal ai_prompt_versions(:generatechecks_live), first.previous
    assert_nil ai_prompt_versions(:generatechecks_live).previous
  end

  test "a backup has a cause, a named version a name, and the others neither cause" do
    versions = ai_prompts(:generatechecks).versions

    assert_not versions.build(content: "prompt", kind: "other").valid?
    assert_not versions.build(content: "prompt", kind: "backup").valid?
    assert_not versions.build(content: "prompt", kind: "backup", cause: "other").valid?
    assert_not versions.build(content: "prompt", kind: "named").valid?
    assert_not versions.build(content: "prompt", kind: "published", cause: "restore").valid?
    assert versions.build(content: "prompt", kind: "named", name: "kratšie").valid?
  end

  test "is never changed once saved" do
    version = ai_prompt_versions(:generatechecks_live)

    assert_raises(ActiveRecord::ReadOnlyRecord) { version.update!(content: "changed") }
  end

  test "says how it came to be, the cause of a backup" do
    assert_equal "import", ai_prompt_versions(:generatechecks_live).origin_label
    assert_equal "prepísaná pri súbehu", ai_prompts(:generatechecks).versions.back_up!("prompt", cause: "conflict").origin_label
  end

  test "a publication is of a version of its prompt" do
    publication = ai_prompts(:moderatecomments).publications.build(version: ai_prompt_versions(:generatechecks_live))

    assert_not publication.valid?
  end
end
