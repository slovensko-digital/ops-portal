# Asks Gemini how inappropriate a comment on an issue is. Used by Issues::ModerateCommentJob
# and by the admin prompt playground, so the playground sends exactly the request the job does.
module Ai
  class CommentModeration
    PROMPT_NAME = "moderatecomments"
    LABEL = "Moderovanie komentárov"

    # scored 0.0-1.0, a criterion counts as flagged above FLAGGED_SCORE
    CRITERIA = {
      "irrelevant" => "irelevantný",
      "vulgar" => "vulgárny",
      "insulting" => "urážlivý",
      "sarcastic" => "sarkastický",
      "political" => "politický"
    }.freeze
    FLAGGED_SCORE = 0.5

    RESPONSE_SCHEMA = {
      type: "OBJECT",
      properties: {
        irrelevant: { type: "NUMBER", description: "Confidence score 0.0-1.0 for off-topic or spam content" },
        vulgar: { type: "NUMBER", description: "Confidence score 0.0-1.0 for vulgarity, coarse language, and swearing" },
        insulting: { type: "NUMBER", description: "Confidence score 0.0-1.0 for personal insults or attacks on officials" },
        sarcastic: { type: "NUMBER", description: "Confidence score 0.0-1.0 for destructive sarcasm, irony, or mocking" },
        political: { type: "NUMBER", description: "Confidence score 0.0-1.0 for political attacks or election agitation" },
        overall_score: { type: "NUMBER", description: "Overall inappropriateness confidence score from 0.0 to 1.0" },
        reason: { type: "STRING", description: "Short explanation of the evaluation in Slovak language" }
      },
      required: %w[irrelevant vulgar insulting sarcastic political overall_score reason]
    }.freeze

    def self.test_case_class = Ai::PromptTestCases::CommentModeration
    def self.checks_editor? = false

    def self.generate(...)
      request(...).result
    end

    # The Gemini::Response, with the token usage next to the evaluation.
    def self.request(issue_title:, issue_description:, comment_text:, system_prompt: Ai::Prompt.get(PROMPT_NAME), **gemini_options)
      Gemini.request(
        system_prompt:,
        messages: [ { issue_title:, issue_description:, comment_text: }.to_json ],
        response_schema: RESPONSE_SCHEMA,
        **gemini_options
      )
    end

    def self.hide?(evaluation)
      evaluation["overall_score"].to_f >= ENV.fetch("COMMENT_AUTO_HIDE_THRESHOLD", 0.9).to_f
    end

    def self.flagged_criteria(evaluation)
      CRITERIA.keys.select { evaluation[_1].to_f > FLAGGED_SCORE }
    end
  end
end
