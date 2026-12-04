# Test cases of every prompt keep what they expect here: check titles for generatechecks,
# criteria for moderatecomments, "category / subcategory" for generatesuggestions.
class RenameExpectedCheckTitlesOnAiPromptTestCases < ActiveRecord::Migration[8.1]
  def change
    rename_column :ai_prompt_test_cases, :expected_check_titles, :expected
  end
end
