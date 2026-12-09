class CreateAiPrompts < ActiveRecord::Migration[8.1]
  def change
    # A system prompt the portal sends to Gemini, see Ai::Prompt.
    create_table :ai_prompts do |t|
      t.string :name, null: false, index: { unique: true }
      t.timestamps
    end

    # The draft: the working copy of a prompt, one per prompt, shared by all admins and saved as they type.
    # The only text that changes in place.
    create_table :ai_prompt_drafts do |t|
      t.references :prompt, null: false, index: { unique: true }, foreign_key: { to_table: :ai_prompts, on_delete: :cascade }
      t.text :content, null: false
      # optimistic locking: raised by every save, a save based on an older one is refused
      t.integer :lock_version, null: false, default: 0
      t.references :updated_by, foreign_key: { to_table: :users, on_delete: :nullify }
      # the admins who changed the draft since the last publication
      t.bigint :editor_ids, array: true, null: false, default: []
      t.timestamps
    end

    # A version: a saved copy of the text of a prompt, never changed. kind: how it came to be
    # (Ai::PromptVersion::KINDS), cause: why a backup was taken, name: given to a named version.
    create_table :ai_prompt_versions do |t|
      t.references :prompt, null: false, index: false, foreign_key: { to_table: :ai_prompts, on_delete: :cascade }
      t.text :content, null: false
      t.string :kind, null: false
      t.string :cause
      t.string :name
      t.references :author, foreign_key: { to_table: :users, on_delete: :nullify }
      t.datetime :created_at, null: false
    end

    add_index :ai_prompt_versions, [ :prompt_id, :created_at ]

    # A publication: a version made live. The live version of a prompt is the one published last.
    create_table :ai_prompt_publications do |t|
      t.references :prompt, null: false, index: false, foreign_key: { to_table: :ai_prompts, on_delete: :cascade }
      t.references :version, null: false, foreign_key: { to_table: :ai_prompt_versions }
      t.references :published_by, foreign_key: { to_table: :users, on_delete: :nullify }
      t.string :note
      t.datetime :published_at, null: false
    end

    add_index :ai_prompt_publications, [ :prompt_id, :published_at ]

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
  end
end
