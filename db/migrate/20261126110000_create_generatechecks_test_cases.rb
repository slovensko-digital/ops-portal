# Starting test cases for the admin prompt playground, written against the production prompt.
#
# Self-contained (its own record class, no app models) so it keeps working when the models change.
# The column is renamed to expected later, by RenameExpectedCheckTitlesOnAiPromptTestCases.
class CreateGeneratechecksTestCases < ActiveRecord::Migration[8.1]
  class TestCase < ActiveRecord::Base
    self.table_name = "ai_prompt_test_cases"
  end

  def up
    YAML.load_file(Rails.root.join("db/seeds/fixtures/ai_prompt_test_cases.yml")).each do |attributes|
      TestCase.find_or_create_by!(prompt_name: "generatechecks", name: attributes.fetch("name")) do |test_case|
        test_case.input = attributes.slice("title", "description", "address")
        test_case.expected_check_titles = attributes.fetch("expected")
      end
    end
  end

  def down
    # the cases may have been edited in the playground since, keep them
  end
end
