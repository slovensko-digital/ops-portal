# Asks Gemini to suggest issues from the photos of a draft. Used by Issues::Draft::GenerateSuggestionsJob
# and by the admin prompt playground, so the playground sends exactly the request the job does.
module Ai
  class DraftSuggestions
    PROMPT_NAME = "generatesuggestions"
    LABEL = "Návrhy podnetu z fotiek"

    # no test cases: how to judge its suggestions is not settled yet
    def self.test_case_class = nil
    def self.checks_editor? = false

    def self.generate(...)
      request(...).result
    end

    # photos: attachments with an :llm variant. The Gemini::Response, with the token usage next to the suggestions.
    def self.request(photos:, system_prompt: Ai::Prompt.get(PROMPT_NAME), **gemini_options)
      Gemini.request(messages: [ "" ] + photos.to_a, system_prompt:, **gemini_options)
    end
  end
end
