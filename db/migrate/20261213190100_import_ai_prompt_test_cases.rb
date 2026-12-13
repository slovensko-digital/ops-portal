# Starting test cases of the generatechecks prompt for the admin prompt playground, written against the
# production prompt. Development databases get them from db/seeds/ai_prompt_test_cases.rb.
#
# Self-contained (its own record class, no app models) so it keeps working when the models change.
# A case that already exists (by name) is skipped.
class ImportAiPromptTestCases < ActiveRecord::Migration[8.1]
  class Prompt < ActiveRecord::Base
    self.table_name = "ai_prompts"
  end

  class TestCase < ActiveRecord::Base
    self.table_name = "ai_prompt_test_cases"
    self.inheritance_column = nil
  end

  def up
    # a database without the prompt gets it, and the cases, from the seeds
    prompt_id = Prompt.find_by(name: "generatechecks")&.id
    return unless prompt_id

    YAML.load_file(Rails.root.join("db/seeds/fixtures/ai_prompt_test_cases.yml")).each do |attributes|
      TestCase.find_or_create_by!(prompt_id:, type: "Ai::PromptTestCases::GenerateChecks", name: attributes.fetch("name")) do |test_case|
        test_case.input = attributes.slice("title", "description", "address")
        test_case.expected = attributes.fetch("expected")
      end
    end
  end

  def down
    # the cases may have been edited in the playground since, keep them
  end
end
