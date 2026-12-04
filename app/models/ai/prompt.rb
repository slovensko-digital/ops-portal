# A system prompt sent to Gemini. Its versions are snapshots, the live one is what production
# sends. Admins edit, test and publish prompts in the prompt playground (/admin/prompt_playground).
# == Schema Information
#
# Table name: ai_prompts
#
#  id               :bigint           not null, primary key
#  live_snapshot_id :bigint           not null
#  name             :string           not null
#  created_at       :datetime         not null
#  updated_at       :datetime         not null
#
module Ai
  class Prompt < ApplicationRecord
    self.table_name = "ai_prompts"

    class PromptNotFoundException < StandardError
    end

    # another version was published since the edit being published started
    class StaleVersion < StandardError
    end

    # the checks of the version being published are not complete, the message says what is missing
    class InvalidChecks < StandardError
    end

    # The prompts the portal sends, in the order the playground lists them, with the class of their
    # test cases. checks: the prompt has checks (Ai::PromptCheck) edited apart from its text.
    KINDS = {
      "generatechecks" => { label: "Kontroly podnetu", test_case_class: "Ai::PromptTestCases::IssueChecks", checks: true },
      "generatesuggestions" => { label: "Návrhy podnetu z fotiek", test_case_class: "Ai::PromptTestCases::DraftSuggestions" },
      "moderatecomments" => { label: "Moderovanie komentárov", test_case_class: "Ai::PromptTestCases::CommentModeration" }
    }.freeze

    belongs_to :live_snapshot, class_name: "Ai::PromptSnapshot"
    has_many :snapshots, -> { order(created_at: :desc, id: :desc) },
             class_name: "Ai::PromptSnapshot", foreign_key: :prompt_name, primary_key: :name, inverse_of: false

    validates :name, inclusion: { in: KINDS.keys }

    scope :in_playground_order, -> { in_order_of(:name, KINDS.keys) }

    def self.get(prompt_name)
      replace_placeholders(raw(prompt_name))
    end

    # The live version with its checks written in, other placeholders not yet replaced.
    def self.raw(prompt_name)
      live = PromptSnapshot.find_by(id: where(name: prompt_name).select(:live_snapshot_id)) || raise(PromptNotFoundException, prompt_name)
      live.text
    end

    # Creates the prompt with the content as its live version, used to start a fresh database.
    # A prompt with checks gets them out of the content's checks dictionary.
    def self.create_published!(name:, content:, note: nil)
      checks = []
      content, checks = PromptCheck.extract(content) || [ content, checks ] if KINDS.dig(name, :checks)

      transaction do
        snapshot = PromptSnapshot.create!(prompt_name: name, content:, checks:, reason: "imported", note:, published_at: Time.current)
        create!(name:, live_snapshot: snapshot)
      end
    end

    # The class name comes from KINDS, never from input; KeyError for a name not in it.
    def self.test_case_class(name)
      KINDS.fetch(name).fetch(:test_case_class).constantize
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

    def checks?
      KINDS.fetch(name).fetch(:checks, false)
    end

    def test_cases
      test_case_class.order(:created_at)
    end

    def content
      live_snapshot.content
    end

    # Makes the content and checks the live version. Reuses the latest snapshot when it holds the
    # same ones, so publishing what was just snapshotted does not add a copy of it.
    # based_on: the id of the live snapshot the edit started from. Raises StaleVersion when another
    # version was published since, so it is not replaced unseen, and InvalidChecks when a check is
    # not complete.
    def publish!(content, by:, based_on:, checks: [], note: nil)
      transaction do
        lock!
        raise StaleVersion, name if live_snapshot_id != based_on

        problems = PromptCheck.problems(content, checks)
        raise InvalidChecks, problems.join(" ") if problems.any?

        latest = snapshots.first
        snapshot = if latest&.same_as?(content, checks)
          latest.tap { _1.update!(note: note.presence || _1.note) }
        else
          PromptSnapshot.create!(prompt_name: name, content:, checks:, reason: "published", note: note.presence, author: by)
        end
        snapshot.update!(published_at: Time.current, published_by: by)
        update!(live_snapshot: snapshot)
        snapshot
      end
    end
  end
end
