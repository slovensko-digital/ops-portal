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

    CHECKS_HEADING = /\A## Checks dictionary[ \t]*\z/
    DISABLED = /\AEnabled:[ \t]*false[ \t]*\z/
    FENCE = "```"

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
        system_prompt: without_disabled_checks(system_prompt),
        messages: [ data ],
        response_schema: RESPONSE_SCHEMA,
        **gemini_options
      )

      response.with(result: sanitize_more_info_urls(response.result))
    end

    # The prompt without the checks an admin disabled in the playground's checks view: a check with an
    # "Enabled: false" line (a check without an Enabled line is enabled). The model never sees them, so it
    # never returns them. The text is read the way the checks view (prompt-checks) reads it: a check runs from its Title:
    # line to the next one, its --- line included, and a line in its Info block (```) is not a field.
    # The prompt comes back as it is when no check is disabled.
    def self.without_disabled_checks(prompt)
      lines = prompt.lines
      heading = lines.index { CHECKS_HEADING.match?(it.chomp) }
      return prompt unless heading

      head = lines[..heading]
      checks = []
      fenced = false
      lines[(heading + 1)..].each do |line|
        text = line.chomp
        if !fenced && text.start_with?("Title:")
          checks << { lines: [ line ], disabled: false }
          next
        end

        (checks.last&.dig(:lines) || head) << line
        if text == FENCE
          fenced = !fenced
        elsif !fenced && checks.any? && DISABLED.match?(text)
          checks.last[:disabled] = true
        end
      end
      return prompt if checks.none? { it[:disabled] }

      kept = head + checks.reject { it[:disabled] }.flat_map { it[:lines] }
      # the --- line after the last check kept, when the checks after it were disabled
      kept.pop while kept.size > heading + 1 && kept.last.strip.in?([ "", "---" ])
      kept.join.chomp + "\n"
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
