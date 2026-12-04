# Adds the generatechecks test cases from fixtures/ai_prompt_test_cases.yml that are not there yet.
# Production got them on deploy, by the ImportAiPromptTestCases data migration.
prompt = Ai::Prompt.find_by!(name: "generatechecks")

YAML.load_file(Rails.root.join("db/seeds/fixtures/ai_prompt_test_cases.yml")).each do |attributes|
  prompt.test_case_class.find_or_create_by!(prompt:, name: attributes.fetch("name")) do |test_case|
    test_case.assign_attributes(attributes.except("name"))
  end
end
