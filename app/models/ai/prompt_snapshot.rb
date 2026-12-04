# A version of a prompt in the history of its draft, see Ai::Prompt. Shared by all admins, who restore
# them into the draft in the prompt playground. The prompt's live version is the snapshot published last.
# == Schema Information
#
# Table name: ai_prompt_snapshots
#
#  id              :bigint           not null, primary key
#  author_id       :bigint
#  prompt_id       :bigint           not null
#  published_by_id :bigint
#  content         :text             not null
#  note            :string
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

    belongs_to :prompt, class_name: "Ai::Prompt"
    belongs_to :author, class_name: "User", optional: true
    belongs_to :published_by, class_name: "User", optional: true

    validates :content, presence: true
    validates :reason, inclusion: { in: REASONS.keys }

    # newest first: the first one is the live version
    scope :published, -> { where.not(published_at: nil).order(published_at: :desc, id: :desc) }

    # Creates the snapshot unless the latest snapshot of the prompt has the same content.
    # Returns the new snapshot, or nil when nothing was created.
    def self.take(prompt:, content:, reason:, note: nil, author: nil)
      return if prompt.snapshots.pick(:content) == content

      prompt.snapshots.create!(content:, reason:, note: note.presence, author:)
    end

    # The snapshot of the prompt taken before this one, nil for the first.
    def previous
      prompt.snapshots.where("(created_at, id) < (?, ?)", created_at, id).first
    end

    def reason_label
      REASONS.fetch(reason)
    end

    def published?
      published_at.present?
    end
  end
end
