class Issues::Draft::GenerateSuggestionsJob < ApplicationJob
  queue_as :default
  queue_with_priority ASAP

  def perform(draft)
    draft.suggestions = generate_suggestions(draft)
    draft.save!
  end

  private

  def generate_suggestions(draft)
    Ai::GenerateSuggestions.generate(photos: draft.photos)
  rescue Gemini::Error
    []
  end
end
