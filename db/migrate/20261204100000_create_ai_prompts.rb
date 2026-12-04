class CreateAiPrompts < ActiveRecord::Migration[8.1]
  def change
    add_column :ai_prompt_snapshots, :published_at, :datetime
    add_reference :ai_prompt_snapshots, :published_by, foreign_key: { to_table: :users, on_delete: :nullify }

    create_table :ai_prompts do |t|
      t.string :name, null: false, index: { unique: true }
      # restrict: the live version can't be deleted, pruning skips it
      t.references :live_snapshot, null: false, foreign_key: { to_table: :ai_prompt_snapshots }
      t.timestamps
    end
  end
end
