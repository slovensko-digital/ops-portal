# A saved copy of the text of a prompt, see Ai::Prompt. Never changed once saved. Shared by all admins,
# who see them in the history of the prompt playground and restore them into the draft.
# kind says how it came to be:
# - named: an admin saved the draft under a name (Uložiť verziu),
# - backup: the draft, taken before something overwrote it, cause says what: a restored version,
#   discarding the changes, or another admin's edit in a conflict,
# - published: the draft at its publication, when no version held it yet,
# - imported: the first version of the prompt.
# A version is live when it was published last, see Ai::PromptPublication.
# == Schema Information
#
# Table name: ai_prompt_versions
#
#  id         :bigint           not null, primary key
#  author_id  :bigint
#  prompt_id  :bigint           not null
#  cause      :string
#  content    :text             not null
#  kind       :string           not null
#  name       :string
#  created_at :datetime         not null
#
module Ai
  class PromptVersion < ApplicationRecord
    self.table_name = "ai_prompt_versions"

    KINDS = {
      "named" => "uložená verzia",
      "backup" => "záloha",
      "published" => "pri publikovaní",
      "imported" => "import"
    }.freeze

    BACKUP_CAUSES = {
      "restore" => "pred obnovením",
      "discard" => "pred zahodením zmien",
      "conflict" => "prepísaná pri súbehu"
    }.freeze

    belongs_to :prompt, class_name: "Ai::Prompt", inverse_of: :versions
    belongs_to :author, class_name: "User", optional: true
    has_many :publications, -> { order(published_at: :desc, id: :desc) }, class_name: "Ai::PromptPublication", foreign_key: :version_id,
                                                                          inverse_of: :version, dependent: :restrict_with_exception
    has_one :last_publication, -> { order(published_at: :desc, id: :desc) }, class_name: "Ai::PromptPublication", foreign_key: :version_id

    validates :content, presence: true
    validates :kind, inclusion: { in: KINDS.keys }
    validates :cause, inclusion: { in: BACKUP_CAUSES.keys }, if: :backup?
    validates :cause, absence: true, unless: :backup?
    validates :name, presence: true, if: :named?

    # Backs up the draft content, called on the versions of a prompt. Nothing is added when the latest
    # version holds the content. Returns the new version, or nil.
    def self.back_up!(content, cause:, author: nil)
      return if pick(:content) == content

      create!(content:, kind: "backup", cause:, author:)
    end

    def readonly?
      persisted? || super
    end

    def backup?
      kind == "backup"
    end

    def named?
      kind == "named"
    end

    # The version of the prompt saved before this one, nil for the first.
    def previous
      prompt.versions.where("(created_at, id) < (?, ?)", created_at, id).first
    end

    # How it came to be, in Slovak: the cause of a backup, the kind of the others.
    def origin_label
      backup? ? BACKUP_CAUSES.fetch(cause) : KINDS.fetch(kind)
    end
  end
end
