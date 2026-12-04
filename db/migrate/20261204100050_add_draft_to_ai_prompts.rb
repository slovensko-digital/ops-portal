# The playground edits one draft per prompt, shared by all admins and saved on the server as they type
# (Ai::Prompt#save_draft!). It starts as the live version. Snapshots are now the history of the draft, taken
# only on events: a version named by hand, before a restore or a discard, at publishing, when a conflict
# overwrites a draft. The automatic ones were disposable (only the newest 50 were kept) and are dropped.
#
# Dated before ImportAiPromptsFromCms, which creates the prompts with their draft.
class AddDraftToAiPrompts < ActiveRecord::Migration[8.1]
  def up
    add_column :ai_prompts, :draft_content, :text
    # raised by every save, an admin's save based on an older one is refused
    add_column :ai_prompts, :draft_version, :integer, null: false, default: 0
    add_reference :ai_prompts, :draft_updated_by, foreign_key: { to_table: :users, on_delete: :nullify }
    add_column :ai_prompts, :draft_updated_at, :datetime
    # the admins who changed the draft since the last publish
    add_column :ai_prompts, :draft_editor_ids, :bigint, array: true, null: false, default: []

    execute <<~SQL
      UPDATE ai_prompts SET draft_content = ai_prompt_snapshots.content
      FROM ai_prompt_snapshots WHERE ai_prompt_snapshots.id = ai_prompts.live_snapshot_id
    SQL
    change_column_null :ai_prompts, :draft_content, false

    execute "UPDATE ai_prompt_snapshots SET reason = 'discard' WHERE reason = 'live_reload'"
    execute "UPDATE ai_prompt_snapshots SET reason = 'restore' WHERE reason = 'revert'"
    execute "UPDATE ai_prompt_snapshots SET reason = 'published' WHERE reason = 'auto' AND published_at IS NOT NULL"
    execute "DELETE FROM ai_prompt_snapshots WHERE reason = 'auto'"
  end

  def down
    remove_column :ai_prompts, :draft_editor_ids
    remove_column :ai_prompts, :draft_updated_at
    remove_reference :ai_prompts, :draft_updated_by
    remove_column :ai_prompts, :draft_version
    remove_column :ai_prompts, :draft_content

    execute "UPDATE ai_prompt_snapshots SET reason = 'live_reload' WHERE reason = 'discard'"
    execute "UPDATE ai_prompt_snapshots SET reason = 'revert' WHERE reason = 'restore'"
    execute "DELETE FROM ai_prompt_snapshots WHERE reason = 'conflict' AND published_at IS NULL"
  end
end
