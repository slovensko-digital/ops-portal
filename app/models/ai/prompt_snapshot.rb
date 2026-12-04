# A version of a prompt in the history of its draft, see Ai::Prompt. Shared by all admins, who restore
# them into the draft in the prompt playground. The prompt's live version is a snapshot too.
# == Schema Information
#
# Table name: ai_prompt_snapshots
#
#  id              :bigint           not null, primary key
#  author_id       :bigint
#  published_by_id :bigint
#  content         :text             not null
#  note            :string
#  prompt_name     :string           not null
#  reason          :string           not null
#  published_at    :datetime
#  created_at      :datetime         not null
#  updated_at      :datetime         not null
#
module Ai
  class PromptSnapshot < ApplicationRecord
    self.table_name = "ai_prompt_snapshots"

    REASONS = {
      "manual" => "uložená verzia",
      "restore" => "pred obnovením",
      "discard" => "pred zahodením zmien",
      "conflict" => "prepísaná pri súbehu",
      "published" => "pri publikovaní",
      "imported" => "import"
    }.freeze

    belongs_to :author, class_name: "User", optional: true
    belongs_to :published_by, class_name: "User", optional: true

    validates :prompt_name, :content, presence: true
    validates :reason, inclusion: { in: REASONS.keys }

    scope :for_prompt, ->(prompt_name) { where(prompt_name:).order(created_at: :desc, id: :desc) }

    # Creates the snapshot unless the latest snapshot of the prompt has the same content.
    # Returns the new snapshot, or nil when nothing was created.
    def self.take(prompt_name:, content:, reason:, note: nil, author: nil)
      return if for_prompt(prompt_name).pick(:content) == content

      create!(prompt_name:, content:, reason:, note: note.presence, author:)
    end

    # The snapshot of the prompt taken before this one, nil for the first.
    def previous
      self.class.for_prompt(prompt_name).where("(created_at, id) < (?, ?)", created_at, id).first
    end

    def reason_label
      REASONS.fetch(reason)
    end

    def published?
      published_at.present?
    end
  end
end
