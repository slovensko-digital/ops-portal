# The AI prompts, published from db/seeds/fixtures/ai_prompt_*.md. Prompts already present are left as they are.
# Existing databases got them from the CMS, by the ImportAiPromptsFromCms migration.
Ai::Prompt::DEFINITIONS.each_key do |name|
  next if Ai::Prompt.exists?(name:)

  Ai::Prompt.create_published!(
    name:,
    content: Rails.root.join("db/seeds/fixtures/ai_prompt_#{name}.md").read,
    note: "Importované z db/seeds/fixtures"
  )
end
