# A system prompt sent to Gemini. Admins edit, test and publish prompts in the prompt playground
# (/admin/prompt_playground). Each prompt has one draft, shared by all admins and saved as they type, and
# a history of snapshots: versions named by hand, the draft before it was replaced (restore, discard,
# conflict) and every published version. The live snapshot is what production sends.
# == Schema Information
#
# Table name: ai_prompts
#
#  id                  :bigint           not null, primary key
#  draft_updated_by_id :bigint
#  live_snapshot_id    :bigint           not null
#  draft_content       :text             not null
#  draft_editor_ids    :bigint           default([]), not null, is an Array
#  draft_version       :integer          default(0), not null
#  name                :string           not null
#  draft_updated_at    :datetime
#  created_at          :datetime         not null
#  updated_at          :datetime         not null
#
module Ai
  class Prompt < ApplicationRecord
    self.table_name = "ai_prompts"

    class PromptNotFoundException < StandardError
    end

    # another version was published since the edit being published started
    class StaleVersion < StandardError
    end

    # another admin saved the draft since the version the admin's change is based on
    class DraftConflict < StandardError
    end

    # The prompts the portal sends, in the order the playground lists them, with the class of their
    # test cases; a prompt without one has no test cases (generatesuggestions: how to judge its suggestions
    # is not settled yet). checks_editor: the playground can show the checks dictionary of the text as a list
    # of checks and edit them one by one, it writes them back into the text.
    KINDS = {
      "generatechecks" => { label: "Kontroly podnetu", test_case_class: "Ai::PromptTestCases::IssueChecks", checks_editor: true },
      "generatesuggestions" => { label: "Návrhy podnetu z fotiek" },
      "moderatecomments" => { label: "Moderovanie komentárov", test_case_class: "Ai::PromptTestCases::CommentModeration" }
    }.freeze

    belongs_to :live_snapshot, class_name: "Ai::PromptSnapshot"
    belongs_to :draft_updated_by, class_name: "User", optional: true
    has_many :snapshots, -> { order(created_at: :desc, id: :desc) },
             class_name: "Ai::PromptSnapshot", foreign_key: :prompt_name, primary_key: :name, inverse_of: false

    validates :name, inclusion: { in: KINDS.keys }

    scope :in_playground_order, -> { in_order_of(:name, KINDS.keys) }

    def self.get(prompt_name)
      replace_placeholders(raw(prompt_name))
    end

    # The live version, placeholders not yet replaced.
    def self.raw(prompt_name)
      PromptSnapshot.where(id: where(name: prompt_name).select(:live_snapshot_id)).pick(:content) || raise(PromptNotFoundException, prompt_name)
    end

    # Creates the prompt with the content as its live version, used to start a fresh database.
    def self.create_published!(name:, content:, note: nil)
      transaction do
        snapshot = PromptSnapshot.create!(prompt_name: name, content:, reason: "imported", note:, published_at: Time.current)
        create!(name:, live_snapshot: snapshot, draft_content: content)
      end
    end

    # The class name comes from KINDS, never from input; KeyError for a name not in it, nil for a prompt
    # without test cases.
    def self.test_case_class(name)
      KINDS.fetch(name)[:test_case_class]&.constantize
    end

    def self.replace_placeholders(content)
      content.gsub("{{ CATEGORIES_TABLE }}") { generate_categories_table }
    end

    private_class_method def self.generate_categories_table
      table_rows = []

      Issues::Category.non_legacy.order(:name).each do |category|
        category.subcategories.non_legacy.order(:name).each do |subcategory|
          if subcategory.subtypes.non_legacy.any?
            subcategory.subtypes.non_legacy.order(:name).each do |subtype|
              table_rows << "| #{category.name} | #{subcategory.name} | #{subtype.name} |"
            end
          else
            table_rows << "| #{category.name} | #{subcategory.name} | - |"
          end
        end
      end

      "| category | subcategory | subtype |\n| -------- | ----------- | ------- |\n" + table_rows.join("\n")
    end

    def to_param
      name
    end

    def label
      KINDS.fetch(name).fetch(:label)
    end

    def test_case_class
      self.class.test_case_class(name)
    end

    def testable?
      test_case_class.present?
    end

    def checks_editor?
      KINDS.fetch(name).fetch(:checks_editor, false)
    end

    def test_cases
      testable? ? test_case_class.order(:created_at) : Ai::PromptTestCase.none
    end

    def content
      live_snapshot.content
    end

    def draft_changed?
      draft_content != content
    end

    # The admins who changed the draft since the last publish.
    def draft_editors
      User.where(id: draft_editor_ids)
    end

    # Saves the draft as the admin typed it. version: the draft_version the admin's change is based on.
    # Raises DraftConflict when another admin saved the draft since, so it is not overwritten unseen, unless
    # they saved the same text: the checks view writes a draft written otherwise the same way on every page.
    # keep_overwritten: the admin chose their change over the other admin's, that one goes to the history.
    def save_draft!(content, by:, version:, keep_overwritten: false)
      transaction do
        lock!
        return self if content == draft_content

        lock_draft!(version)
        record_draft!("conflict", by: draft_updated_by) if keep_overwritten
        write_draft!(content, by:)
      end
    end

    # Replaces the draft with a version from the history (reason restore) or the live version (discard).
    # The draft goes to the history first.
    def replace_draft!(content, reason:, by:)
      transaction do
        lock!
        record_draft!(reason, by:)
        write_draft!(content, by:)
      end
    end

    # Names the draft in the history: the newest snapshot when it holds the draft and was never published
    # (a published one keeps its note), a new one otherwise. version as in save_draft!.
    def save_version!(title, by:, version:)
      transaction do
        lock_draft!(version)
        latest = snapshots.first
        if latest&.content == draft_content && !latest.published?
          latest.tap { _1.update!(note: title) }
        else
          PromptSnapshot.create!(prompt_name: name, content: draft_content, reason: "manual", note: title, author: by)
        end
      end
    end

    # Publishes the draft. based_on as in publish!, version as in save_draft!: the admin publishes the draft they saw.
    def publish_draft!(by:, based_on:, version:, note: nil)
      transaction do
        lock_draft!(version)
        publish!(draft_content, by:, based_on:, note:)
      end
    end

    # Makes the content the live version. Reuses the latest snapshot when it holds the same content,
    # so publishing a version that was just named does not add a copy of it.
    # based_on: the id of the live snapshot the edit started from. Raises StaleVersion when another
    # version was published since, so it is not replaced unseen.
    def publish!(content, by:, based_on:, note: nil)
      transaction do
        lock!
        raise StaleVersion, name if live_snapshot_id != based_on

        latest = snapshots.first
        snapshot = if latest&.content == content
          latest.tap { _1.update!(note: note.presence || _1.note) }
        else
          PromptSnapshot.create!(prompt_name: name, content:, reason: "published", note: note.presence, author: by)
        end
        snapshot.update!(published_at: Time.current, published_by: by)
        update!(live_snapshot: snapshot, draft_editor_ids: (draft_content == content ? [] : draft_editor_ids))
        snapshot
      end
    end

    private

    def lock_draft!(version)
      lock!
      raise DraftConflict, name if draft_version != version
    end

    # The live version is in the history already.
    def record_draft!(reason, by:)
      PromptSnapshot.take(prompt_name: name, content: draft_content, reason:, author: by) if draft_changed?
    end

    def write_draft!(content, by:)
      return self if content == draft_content

      editors = content == self.content ? [] : draft_editor_ids | [ by&.id ].compact
      update!(draft_content: content, draft_version: draft_version + 1, draft_updated_by: by, draft_updated_at: Time.current,
              draft_editor_ids: editors)
    end
  end
end
