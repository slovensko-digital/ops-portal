# A comment on an issue and how the moderatecomments prompt should judge it. Either the comment
# is ok: no criterion flagged and it is not hidden. Or it is not: the expected criteria are flagged,
# other criteria may be flagged too.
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
    class ModerateComments < Ai::PromptTestCase
      VERDICTS = { "ok" => "Komentár je v poriadku", "flagged" => "Komentár je nevhodný" }.freeze
      # when a case passes, shown above the cases
      RULE = "Test prejde, ak má každé očakávané kritérium skóre nad 0,5. Pri komentári v poriadku žiadne kritérium nesmie byť nad 0,5 a komentár sa nesmie skryť."

      store_accessor :input, :issue_title, :issue_description, :comment_text

      attr_writer :verdict

      before_validation { self.expected = [] if verdict == "ok" }

      validates :comment_text, presence: true
      validates :verdict, inclusion: { in: VERDICTS.keys }
      validates :expected, presence: { message: "musí obsahovať aspoň jedno kritérium" }, if: -> { verdict == "flagged" }
      validate :expected_are_criteria

      def self.form_attributes = [ :issue_title, :issue_description, :comment_text, :verdict, expected: [] ]

      def verdict
        @verdict || (expected.empty? ? "ok" : "flagged")
      end

      def ok?
        verdict == "ok"
      end

      def flagged_criteria(output) = Ai::ModerateComments.flagged_criteria(output)
      def missing_criteria(output) = expected - flagged_criteria(output)
      def hidden?(output) = Ai::ModerateComments.hide?(output)

      private

      def request(**gemini_options)
        Ai::ModerateComments.request(issue_title:, issue_description:, comment_text:, **gemini_options)
      end

      def passed?(output)
        return false unless output.is_a?(Hash)

        if ok?
          flagged_criteria(output).empty? && !hidden?(output)
        else
          missing_criteria(output).empty?
        end
      end

      def expected_are_criteria
        unknown = expected - Ai::ModerateComments::CRITERIA.keys
        errors.add(:expected, "obsahuje neznáme kritériá: #{unknown.join(", ")}") if unknown.any?
      end
    end
  end
end
