# An input for a prompt and what the prompt is expected to return for it. Admins keep these in
# the prompt playground to see how a prompt or model change affects them. Each prompt has its own
# subclass in Ai::PromptTestCases, picked by prompt_name, which sends the request and judges the output.
# A prompt without a subclass (Ai::Prompt::KINDS) has no test cases.
# == Schema Information
#
# Table name: ai_prompt_test_cases
#
#  id          :bigint           not null, primary key
#  prompt_name :string           not null
#  expected    :string           default([]), not null, is an Array
#  input       :jsonb            not null
#  name        :string           not null
#  created_at  :datetime         not null
#  updated_at  :datetime         not null
#
module Ai
  class PromptTestCase < ApplicationRecord
    self.table_name = "ai_prompt_test_cases"
    self.inheritance_column = "prompt_name"

    RUN_TIMEOUT = 120

    Result = Data.define(:output, :error, :model, :duration, :usage) do
      def initialize(output: nil, error: nil, usage: nil, model:, duration:)
        super
      end

      # USD, nil when the run failed or the model's price is not known
      def cost
        usage&.cost(Gemini.price(model))
      end
    end

    validates :name, presence: true

    def self.sti_class_for(prompt_name)
      Ai::Prompt::KINDS.key?(prompt_name) or raise ActiveRecord::SubclassNotFound, "Unknown prompt #{prompt_name.inspect}"

      Ai::Prompt.test_case_class(prompt_name) or raise ActiveRecord::SubclassNotFound, "Prompt #{prompt_name.inspect} has no test cases"
    end

    def self.sti_name
      Ai::Prompt::KINDS.find { |_name, kind| kind[:test_case_class] == name }&.first || super
    end

    # the form param the subclass expects; the base class keeps it for all
    def self.model_name
      ActiveModel::Name.new(self, nil, "Ai::PromptTestCase")
    end

    # Renames an expected value in the cases that expect it, a check renamed in the playground's checks view.
    # Returns the cases it changed.
    def self.rename_expected!(from, to)
      transaction do
        where("? = ANY(expected)", from).order(:created_at).to_a.each do |test_case|
          test_case.update!(expected: test_case.expected.map { it == from ? to : it })
        end
      end
    end

    # Given one per line or as a list, blanks and duplicates dropped.
    def expected=(values)
      super(Array(values).flat_map { _1.to_s.split(/\r?\n/) }.map(&:strip).compact_blank.uniq)
    end

    def run(prompt:, model:)
      started_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)

      response = request(system_prompt: Ai::Prompt.replace_placeholders(prompt), model:, timeout: RUN_TIMEOUT)

      Result.new(output: response.result, usage: response.usage, model:, duration: elapsed_since(started_at))
    rescue Gemini::Error, Faraday::Error => e
      Result.new(error: e.message, model:, duration: elapsed_since(started_at))
    end

    def status(result)
      if result.error then "error" elsif passed?(result.output) then "pass" else "fail" end
    end

    private

    # The Gemini::Response for the case's input, sent the way production sends it.
    def request(**gemini_options)
      raise NotImplementedError
    end

    def passed?(output)
      raise NotImplementedError
    end

    def elapsed_since(started_at)
      (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started_at).round(1)
    end
  end
end
