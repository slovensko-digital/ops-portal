class AddChecksToAiPromptSnapshots < ActiveRecord::Migration[8.1]
  def change
    add_column :ai_prompt_snapshots, :checks, :jsonb, null: false, default: []
  end
end
