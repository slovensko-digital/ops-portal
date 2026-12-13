# A reported problem and the checks the generatechecks prompt should return for it, exactly.
# No expected check means the problem goes through without a check.
# == Schema Information
#
# Table name: ai_prompt_test_cases
#
#  id         :bigint           not null, primary key
#  type       :string           not null
#  prompt_id  :bigint           not null
#  expected   :string           default([]), not null, is an Array
#  input      :jsonb            not null
#  name       :string           not null
#  created_at :datetime         not null
#  updated_at :datetime         not null
#
module Ai
  module PromptTestCases
    class GenerateChecks < Ai::PromptTestCase
      store_accessor :input, :title, :description, :address

      validates :title, :description, presence: true

      # when a case passes, shown above the cases
      RULE = "Test prejde, ak model vráti presne očakávané kontroly."

      def self.form_attributes = [ :title, :description, :address, expected: [] ]

      def returned_titles(output)
        Array(output).filter_map { _1["title"].to_s.strip.presence if _1.is_a?(Hash) }
      end

      def missing_titles(output) = expected - returned_titles(output)
      def unexpected_titles(output) = returned_titles(output) - expected

      private

      def request(**gemini_options)
        Ai::GenerateChecks.request(title:, description:, address:, **gemini_options)
      end

      def passed?(output)
        output.is_a?(Array) && returned_titles(output).sort == expected.sort
      end
    end
  end
end
