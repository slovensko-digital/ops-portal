# Asks Gemini which checks from the generatechecks prompt a reported problem fails.
# Used by Issues::Draft::GenerateChecksJob and by the admin prompt playground, so the
# playground sends exactly the request the wizard does.
module Ai
  class IssueChecks
    PROMPT_NAME = "generatechecks"
    LABEL = "Kontroly podnetu"

    RESPONSE_SCHEMA = {
      "type": "ARRAY",
      "items": {
        "type": "OBJECT",
        "properties": {
          "title": { "type": "STRING" },
          "info": { "type": "STRING" },
          "more_info": { "type": "STRING" },
          "action": { "type": "STRING" },
          "explanation": { "type": "STRING" }
        },
        required: [ "title", "info", "action" ]
      }
    }.freeze

    def self.test_case_class = Ai::PromptTestCases::IssueChecks

    # The playground shows the checks dictionary of the prompt as a list of checks and edits them one by one,
    # it writes them back into the text.
    def self.checks_editor? = true

    def self.generate(...)
      request(...).result
    end

    # The Gemini::Response, with the token usage next to the checks.
    def self.request(title:, description:, address:, system_prompt: Ai::Prompt.get(PROMPT_NAME), **gemini_options)
      data = { title:, description:, address: }.to_json

      response = Gemini.request(
        system_prompt:,
        messages: [ data ],
        response_schema: RESPONSE_SCHEMA,
        **gemini_options
      )

      response.with(result: sanitize_more_info_urls(response.result))
    end

    def self.sanitize_more_info_urls(checks)
      return checks unless checks.is_a?(Array)

      checks.each do |check|
        next unless check.is_a?(Hash) && check.key?("more_info")

        check["more_info"] = nil unless SafeUrl.allowed?(check["more_info"])
      end

      checks
    end
  end
end
