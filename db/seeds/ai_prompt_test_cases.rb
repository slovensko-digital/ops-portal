# Adds the generatechecks test cases from fixtures/ai_prompt_test_cases.yml that are not there yet.
# Production got them on deploy, by the CreateGeneratechecksTestCases data migration.
YAML.load_file(Rails.root.join("db/seeds/fixtures/ai_prompt_test_cases.yml")).each do |attributes|
  Ai::PromptTestCases::IssueChecks.find_or_create_by!(name: attributes.fetch("name")) do |test_case|
    test_case.assign_attributes(attributes.except("name"))
  end
end
