# The playground no longer loads prompts from the CMS. A snapshot taken before that load is the same
# as one taken before loading the published version now.
class DropCmsReloadPromptSnapshotReason < ActiveRecord::Migration[8.1]
  def up
    execute "UPDATE ai_prompt_snapshots SET reason = 'live_reload' WHERE reason = 'cms_reload'"
  end

  def down
  end
end
