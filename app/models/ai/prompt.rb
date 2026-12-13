# A system prompt sent to Gemini. Admins edit, test and publish prompts in the prompt playground
# (/admin/prompt_playground). A prompt has:
# - a draft (Ai::PromptDraft): the working copy, one per prompt, shared by all admins and saved as they type,
# - versions (Ai::PromptVersion): saved copies of the text, never changed: named by an admin, backups of the
#   draft taken before it was overwritten, and the versions published,
# - publications (Ai::PromptPublication): a version made live. The live version, the one published last,
#   is what production sends.
# == Schema Information
#
# Table name: ai_prompts
#
#  id         :bigint           not null, primary key
#  name       :string           not null
#  created_at :datetime         not null
#  updated_at :datetime         not null
#
module Ai
  class Prompt < ApplicationRecord
    self.table_name = "ai_prompts"

    class PromptNotFoundException < StandardError
    end

    # another version was published since the admin's edit started from the live version
    class LiveVersionChanged < StandardError
    end

    # What the playground knows of each prompt the portal sends, in the order it lists them. The classes that send
    # the prompts (Ai::GenerateChecks, Ai::GenerateSuggestions, Ai::ModerateComments) know nothing of the playground.
    # test_case_class: nil when the prompt has no test cases (how to judge photo suggestions is not settled yet).
    # checks_editor: the playground shows the checks dictionary of the prompt as a list of checks and edits them
    # one by one, it writes them back into the text.
    Definition = Data.define(:name, :label, :test_case_class, :checks_editor) do
      def checks_editor? = checks_editor
    end

    DEFINITIONS = [
      Definition.new(name: Ai::GenerateChecks::PROMPT_NAME, label: "Kontroly podnetu",
                     test_case_class: Ai::PromptTestCases::GenerateChecks, checks_editor: true),
      Definition.new(name: Ai::GenerateSuggestions::PROMPT_NAME, label: "Návrhy podnetu z fotiek",
                     test_case_class: nil, checks_editor: false),
      Definition.new(name: Ai::ModerateComments::PROMPT_NAME, label: "Moderovanie komentárov",
                     test_case_class: Ai::PromptTestCases::ModerateComments, checks_editor: false)
    ].index_by(&:name).freeze

    has_one :draft, class_name: "Ai::PromptDraft", inverse_of: :prompt
    has_many :versions, -> { order(created_at: :desc, id: :desc) }, class_name: "Ai::PromptVersion", inverse_of: :prompt
    has_many :publications, -> { order(published_at: :desc, id: :desc) }, class_name: "Ai::PromptPublication", inverse_of: :prompt
    has_one :live_publication, -> { order(published_at: :desc, id: :desc) }, class_name: "Ai::PromptPublication"
    has_many :test_cases, -> { order(:created_at) }, class_name: "Ai::PromptTestCase", inverse_of: :prompt

    validates :name, inclusion: { in: DEFINITIONS.keys }

    scope :in_playground_order, -> { in_order_of(:name, DEFINITIONS.keys) }

    def self.get(prompt_name)
      replace_placeholders(raw(prompt_name))
    end

    # The live version, placeholders not yet replaced.
    def self.raw(prompt_name)
      find_by(name: prompt_name)&.live_content || raise(PromptNotFoundException, prompt_name)
    end

    # Creates the prompt with the content as its draft and its live version, used to start a fresh database.
    def self.create_published!(name:, content:, note: nil)
      transaction do
        create!(name:).tap do |prompt|
          prompt.create_draft!(content:)
          prompt.publications.create!(version: prompt.versions.create!(content:, kind: "imported"), note:)
        end
      end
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

    # See DEFINITIONS.
    def definition
      DEFINITIONS.fetch(name)
    end

    delegate :label, :test_case_class, :checks_editor?, to: :definition

    def testable?
      test_case_class.present?
    end

    # A test case of the prompt's test case class.
    def build_test_case(attributes = {})
      test_cases.build(attributes.merge(type: test_case_class.sti_name))
    end

    def live_version
      live_publication&.version
    end

    def live_content
      live_version&.content
    end

    # Publishes the draft: makes it the live version. The latest version is published when it holds the
    # draft (a version just named, say), a new version is taken otherwise.
    # published_version_id: the live version the admin's edit started from, raises LiveVersionChanged when
    # another one was published since. draft_lock_version: the draft the admin saw, raises
    # ActiveRecord::StaleObjectError when another admin changed it since. Either way nothing is replaced unseen.
    def publish!(by:, published_version_id:, draft_lock_version:, note: nil)
      transaction do
        draft.lock!
        draft.verify_lock_version!(draft_lock_version)
        lock!
        raise LiveVersionChanged, name if live_version&.id != published_version_id

        latest = versions.first
        version = latest&.content == draft.content ? latest : versions.create!(content: draft.content, kind: "published", author: by)
        publication = publications.create!(version:, published_by: by, note: note.presence)
        draft.published!
        reload_live_publication
        publication
      end
    end
  end
end
