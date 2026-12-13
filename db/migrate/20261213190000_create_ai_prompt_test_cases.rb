class CreateAiPromptTestCases < ActiveRecord::Migration[8.1]
  def change
    # A test case of a prompt in the prompt playground. type: the class of the prompt's test cases
    # (Ai::Prompt#test_case_class). expected: check titles for generatechecks.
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
