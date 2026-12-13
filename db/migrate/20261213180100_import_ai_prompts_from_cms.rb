# Moves the AI prompts from the CMS on the forum to the portal: each one becomes a prompt whose current
# CMS text is its first version, published, and its draft. The CMS pages are kept, they are deleted later.
#
# Self-contained (its own record classes, no app models) so it keeps working when the models change.
# A prompt that already exists is skipped. Where the CMS page is missing (a local database without
# the CMS import) the prompt is taken from db/seeds/fixtures.
class ImportAiPromptsFromCms < ActiveRecord::Migration[8.1]
  PROMPT_NAMES = %w[generatechecks generatesuggestions moderatecomments].freeze

  class CmsPage < ActiveRecord::Base
    self.table_name = "cms_pages"
  end

  class Prompt < ActiveRecord::Base
    self.table_name = "ai_prompts"
  end

  class Draft < ActiveRecord::Base
    self.table_name = "ai_prompt_drafts"
  end

  class Version < ActiveRecord::Base
    self.table_name = "ai_prompt_versions"
  end

  class Publication < ActiveRecord::Base
    self.table_name = "ai_prompt_publications"
  end

  def up
    PROMPT_NAMES.each do |name|
      next if Prompt.exists?(name:)

      content, note = content_for(name)
      prompt = Prompt.create!(name:)
      Draft.create!(prompt_id: prompt.id, content:)
      version = Version.create!(prompt_id: prompt.id, content:, kind: "imported")
      Publication.create!(prompt_id: prompt.id, version_id: version.id, note:, published_at: Time.current)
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
