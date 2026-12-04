class CreateAiPrompts < ActiveRecord::Migration[8.1]
  def change
    # The playground edits one draft per prompt, shared by all admins and saved on the server as they type
    # (Ai::Prompt#save_draft!). It starts as the live version.
    create_table :ai_prompts do |t|
      t.string :name, null: false, index: { unique: true }
      t.text :draft_content, null: false
      # raised by every save, an admin's save based on an older one is refused
      t.integer :draft_version, null: false, default: 0
      t.references :draft_updated_by, foreign_key: { to_table: :users, on_delete: :nullify }
      t.datetime :draft_updated_at
      # the admins who changed the draft since the last publish
      t.bigint :draft_editor_ids, array: true, null: false, default: []
      t.timestamps
    end

    # the history of a prompt's draft, taken on events (Ai::PromptSnapshot::REASONS); the published ones have
    # published_at, the live version is the one published last
    create_table :ai_prompt_snapshots do |t|
      t.references :prompt, null: false, index: false, foreign_key: { to_table: :ai_prompts, on_delete: :cascade }
      t.text :content, null: false
      t.string :reason, null: false
      t.string :note
      t.references :author, foreign_key: { to_table: :users, on_delete: :nullify }
      t.datetime :published_at
      t.references :published_by, foreign_key: { to_table: :users, on_delete: :nullify }
      t.timestamps
    end

    add_index :ai_prompt_snapshots, [ :prompt_id, :created_at ]
    add_index :ai_prompt_snapshots, [ :prompt_id, :published_at ], where: "published_at IS NOT NULL"

    # type: the class of the prompt's test cases (Ai::Prompt#test_case_class).
    # expected: check titles for generatechecks, criteria for moderatecomments
    create_table :ai_prompt_test_cases do |t|
      t.references :prompt, null: false, foreign_key: { to_table: :ai_prompts, on_delete: :cascade }
      t.string :type, null: false
      t.string :name, null: false
      t.jsonb :input, null: false, default: {}
      t.string :expected, array: true, null: false, default: []
      t.timestamps
    end

    create_table :ai_prompt_test_runs do |t|
      t.references :prompt, null: false, foreign_key: { to_table: :ai_prompts, on_delete: :cascade }
      t.text :content, null: false
      t.string :model, null: false
      t.timestamps
    end

    create_table :ai_prompt_test_results do |t|
      t.references :test_run, null: false, foreign_key: { to_table: :ai_prompt_test_runs, on_delete: :cascade }
      t.references :test_case, null: false, foreign_key: { to_table: :ai_prompt_test_cases, on_delete: :cascade }
      t.jsonb :output
      t.text :error
      t.float :duration
      t.integer :input_tokens
      t.integer :output_tokens
      t.datetime :finished_at
      t.timestamps
    end
  end
end
