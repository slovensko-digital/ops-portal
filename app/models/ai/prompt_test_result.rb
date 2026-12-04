# The result of one test case in an Ai::PromptTestRun, unfinished until Ai::RunPromptTestsJob saves it.
# == Schema Information
#
# Table name: ai_prompt_test_results
#
#  id            :bigint           not null, primary key
#  test_case_id  :bigint           not null
#  test_run_id   :bigint           not null
#  duration      :float
#  error         :text
#  input_tokens  :integer
#  output        :jsonb
#  output_tokens :integer
#  finished_at   :datetime
#  created_at    :datetime         not null
#  updated_at    :datetime         not null
#
module Ai
  class PromptTestResult < ApplicationRecord
    self.table_name = "ai_prompt_test_results"

    belongs_to :test_run, class_name: "Ai::PromptTestRun"
    belongs_to :test_case, class_name: "Ai::PromptTestCase"

    scope :finished, -> { where.not(finished_at: nil) }
    scope :unfinished, -> { where(finished_at: nil) }

    # Saves the Ai::PromptTestCase::Result of the case's run.
    def record!(result)
      update!(
        output: result.output,
        error: result.error,
        duration: result.duration,
        input_tokens: result.usage&.input_tokens,
        output_tokens: result.usage&.output_tokens,
        finished_at: Time.current
      )
    end

    def to_result
      usage = Gemini::Usage.new(input_tokens:, output_tokens:) if input_tokens
      Ai::PromptTestCase::Result.new(output:, error:, usage:, model: test_run.model, duration: duration.to_f)
    end
  end
end
