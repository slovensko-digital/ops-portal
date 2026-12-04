# Moves the AI prompts from the CMS on the forum to the portal: each one becomes a prompt with a
# published snapshot of its current CMS version, which is its draft too. The CMS pages are kept, they are
# deleted later.
#
# Self-contained (its own record classes, no app models) so it keeps working when the models change.
# A prompt that already exists is skipped. Where the CMS page is missing (a local database without
# the CMS import) the prompt is taken from db/seeds/fixtures.
class ImportAiPromptsFromCms < ActiveRecord::Migration[8.1]
  PROMPT_NAMES = %w[generatechecks generatesuggestions moderatecomments].freeze

  class CmsPage < ActiveRecord::Base
    self.table_name = "cms_pages"
  end

  class Snapshot < ActiveRecord::Base
    self.table_name = "ai_prompt_snapshots"
  end

  class Prompt < ActiveRecord::Base
    self.table_name = "ai_prompts"
  end

  def up
    PROMPT_NAMES.each do |name|
      next if Prompt.exists?(name:)

      content, note = content_for(name)
      now = Time.current
      snapshot = Snapshot.create!(prompt_name: name, content:, reason: "imported", note:, published_at: now)
      Prompt.create!(name:, live_snapshot_id: snapshot.id, draft_content: content)
    end
  end

  def down
    # the prompts may have been edited and published since, keep them
  end

  private

  def content_for(name)
    page = CmsPage.where("? = ANY(tags)", "prompt:#{name}").order(updated_at: :desc).first
    return [ page.raw, "Importované z CMS" ] if page

    [ File.read(Rails.root.join("db/seeds/fixtures/ai_prompt_#{name}.md")), "Importované z db/seeds/fixtures" ]
  end
end
