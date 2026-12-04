# A reported problem and the checks the generatechecks prompt should return for it, exactly.
# No expected check means the problem goes through without a check.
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
  module PromptTestCases
    class IssueChecks < Ai::PromptTestCase
      store_accessor :input, :title, :description, :address

      # checks that are only in the edited prompt, typed in next to the ones ticked
      attr_accessor :extra_expected

      before_validation { self.expected = expected + [ extra_expected ] if extra_expected.present? }

      validates :title, :description, presence: true

      def self.form_attributes = [ :title, :description, :address, :extra_expected, expected: [] ]

      def returned_titles(output)
        Array(output).filter_map { _1["title"].to_s.strip.presence if _1.is_a?(Hash) }
      end

      def missing_titles(output) = expected - returned_titles(output)
      def unexpected_titles(output) = returned_titles(output) - expected

      private

      def request(**gemini_options)
        Ai::IssueChecks.request(title:, description:, address:, **gemini_options)
      end

      def passed?(output)
        output.is_a?(Array) && returned_titles(output).sort == expected.sort
      end
    end
  end
end
