# A version of a prompt made live, see Ai::Prompt#publish!. The live version of a prompt is the version of
# its latest publication, production sends it from then on. Never changed once saved.
# == Schema Information
#
# Table name: ai_prompt_publications
#
#  id              :bigint           not null, primary key
#  prompt_id       :bigint           not null
#  published_by_id :bigint
#  version_id      :bigint           not null
#  note            :string
#  published_at    :datetime         not null
#
module Ai
  class PromptPublication < ApplicationRecord
    self.table_name = "ai_prompt_publications"

    belongs_to :prompt, class_name: "Ai::Prompt", inverse_of: :publications
    belongs_to :version, class_name: "Ai::PromptVersion", inverse_of: :publications
    belongs_to :published_by, class_name: "User", optional: true

    attribute :published_at, default: -> { Time.current }

    validate :version_of_the_prompt

    def readonly?
      persisted? || super
    end

    private

    def version_of_the_prompt
      errors.add(:version, "is of another prompt") if version && version.prompt_id != prompt_id
    end
  end
end
