# All test cases of a prompt run in the background, started by "Spustiť všetky testy" in the prompt
# playground. Ai::RunPromptTestsJob saves each case's result as soon as it finishes, the page polls for them.
# == Schema Information
#
# Table name: ai_prompt_test_runs
#
#  id         :bigint           not null, primary key
#  prompt_id  :bigint           not null
#  content    :text             not null
#  model      :string           not null
#  created_at :datetime         not null
#  updated_at :datetime         not null
#
module Ai
  class PromptTestRun < ApplicationRecord
    self.table_name = "ai_prompt_test_runs"

    # results still missing by then are given up, e.g. when the worker was restarted mid-run
    GIVE_UP_AFTER = 30.minutes
    # runs only feed the page that started them, older ones are deleted when a new one starts
    KEEP_FOR = 1.day

    belongs_to :prompt, class_name: "Ai::Prompt"
    has_many :results, class_name: "Ai::PromptTestResult", foreign_key: :test_run_id, inverse_of: :test_run

    validates :model, format: { with: Gemini::MODEL_FORMAT }

    # content: the prompt as edited in the playground with its checks written in, other placeholders not yet replaced.
    def self.start!(prompt:, content:, model:)
      # results go with their run, by the foreign key's ON DELETE CASCADE
      where(created_at: ...KEEP_FOR.ago).delete_all

      run = transaction do
        create!(prompt:, content:, model:).tap do |run|
          prompt.test_cases.each { run.results.create!(test_case: it) }
        end
      end
      Ai::RunPromptTestsJob.perform_later(run)
      run
    end

    def finished?
      results.unfinished.none?
    end

    def give_up_if_stale!
      return if created_at > GIVE_UP_AFTER.ago

      results.unfinished.update_all(error: "Test sa nedokončil.", finished_at: Time.current)
    end
  end
end
