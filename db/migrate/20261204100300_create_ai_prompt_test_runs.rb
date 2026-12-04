class CreateAiPromptTestRuns < ActiveRecord::Migration[8.1]
  def change
    create_table :ai_prompt_test_runs do |t|
      t.string :prompt_name, null: false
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
