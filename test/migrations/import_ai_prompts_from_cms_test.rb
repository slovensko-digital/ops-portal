require "test_helper"
require Rails.root.join("db/migrate/20261204100100_import_ai_prompts_from_cms")

class ImportAiPromptsFromCmsTest < ActiveSupport::TestCase
  setup do
    Ai::Prompt.delete_all
    Ai::PromptSnapshot.delete_all
  end

  test "publishes each prompt from its CMS page, or from the seed fixture where the page is missing" do
    cms_categories(:aktuality).pages.create!(title: "AI Prompt: Generate Checks", slug: "generate-checks", text: "-",
                                             raw: "checks prompt from the CMS", tags: [ "prompt:generatechecks" ])

    migrate

    assert_equal Ai::Prompt::KINDS.keys.sort, Ai::Prompt.pluck(:name).sort
    assert_equal "checks prompt from the CMS", Ai::Prompt.raw("generatechecks")
    assert_equal "checks prompt from the CMS", Ai::Prompt.find_by!(name: "generatechecks").draft_content
    assert_equal Rails.root.join("db/seeds/fixtures/ai_prompt_moderatecomments.md").read, Ai::Prompt.raw("moderatecomments")

    live = Ai::Prompt.find_by!(name: "generatechecks").live_snapshot
    assert_equal [ "imported", "Importované z CMS", true ], [ live.reason, live.note, live.published? ]
  end

  test "leaves the prompts that exist as they are" do
    Ai::Prompt.create_published!(name: "moderatecomments", content: "edited in the playground")

    assert_difference -> { Ai::Prompt.count }, 2 do
      migrate
    end
    assert_equal "edited in the playground", Ai::Prompt.raw("moderatecomments")

    assert_no_difference -> { Ai::PromptSnapshot.count } do
      migrate
    end
  end

  private

  def migrate
    ActiveRecord::Migration.suppress_messages { ImportAiPromptsFromCms.new.migrate(:up) }
  end
end
