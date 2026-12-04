# A saved version of a prompt edited in the admin prompt playground, to get back to it later.
# Shared by all admins. The prompt's live version is a snapshot too, see Ai::Prompt#publish!.
# Only the newest AUTO_KEEP automatic snapshots that were never published are kept.
# A prompt with checks (generatechecks) keeps them in checks, its content has {{ CHECKS }} in their place.
# == Schema Information
#
# Table name: ai_prompt_snapshots
#
#  id              :bigint           not null, primary key
#  author_id       :bigint
#  published_by_id :bigint
#  checks          :jsonb            not null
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

    AUTO_KEEP = 50

    REASONS = {
      "manual" => "ručne",
      "live_reload" => "pred načítaním publikovanej verzie",
      "revert" => "pred obnovením snapshotu",
      "auto" => "automaticky",
      "published" => "pri publikovaní",
      "imported" => "import"
    }.freeze

    # the reasons the playground takes snapshots for, the others are set by the server
    TAKEN_REASONS = %w[manual live_reload revert auto].freeze

    belongs_to :author, class_name: "User", optional: true
    belongs_to :published_by, class_name: "User", optional: true

    validates :prompt_name, :content, presence: true
    validates :reason, inclusion: { in: REASONS.keys }

    scope :for_prompt, ->(prompt_name) { where(prompt_name:).order(created_at: :desc, id: :desc) }

    # Creates the snapshot unless the latest snapshot of the prompt has the same content and checks.
    # Returns the new snapshot, or nil when nothing was created.
    def self.take(prompt_name:, content:, reason:, checks: [], note: nil, author: nil)
      return if for_prompt(prompt_name).pick(:content, :checks) == [ content, checks ]

      snapshot = create!(prompt_name:, content:, checks:, reason:, note: note.presence, author:)
      prune_auto(prompt_name)
      snapshot
    end

    def self.prune_auto(prompt_name)
      where(id: for_prompt(prompt_name).where(reason: "auto", published_at: nil).offset(AUTO_KEEP).select(:id)).delete_all
    end

    # The prompt with its checks written in, placeholders like {{ CATEGORIES_TABLE }} not yet replaced.
    def text
      PromptCheck.expand(content, checks)
    end

    def same_as?(content, checks)
      self.content == content && self.checks == checks
    end

    def reason_label
      REASONS.fetch(reason)
    end

    def published?
      published_at.present?
    end
  end
end
