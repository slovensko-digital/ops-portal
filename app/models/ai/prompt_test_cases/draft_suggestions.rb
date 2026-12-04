# Photos of a problem and the categories the generatesuggestions prompt should suggest for them.
# Each expected entry, a category or "category / subcategory", must be among the suggestions.
# No expected entry means the photos show no problem and nothing should be suggested.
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
    class DraftSuggestions < Ai::PromptTestCase
      SEPARATOR = " / "

      # the variant Gemini gets, as in Issues::Draft
      has_many_attached :photos do |photo|
        photo.variant :llm, resize_to_limit: [ 800, 600 ], preprocessed: true
        photo.variant :thumb, resize_to_limit: [ 320, 240 ], preprocessed: true
      end

      validates :photos, presence: true
      validates :photos, image: { message: :invalid_content }

      def self.form_attributes = [ photos: [], expected: [] ]

      def suggested(output)
        Array(output).select { _1.is_a?(Hash) }.map { [ _1["category"], _1["subcategory"] ].compact_blank.join(SEPARATOR) }
      end

      def missing(output)
        expected.reject { |entry| suggested(output).any? { _1 == entry || _1.start_with?(entry + SEPARATOR) } }
      end

      private

      def request(**gemini_options)
        Ai::DraftSuggestions.request(photos:, **gemini_options)
      end

      def passed?(output)
        return false unless output.is_a?(Array)

        expected.empty? ? output.empty? : missing(output).empty?
      end
    end
  end
end
