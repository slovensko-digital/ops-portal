# The working copy of a prompt, see Ai::Prompt: one per prompt, shared by all admins and saved as they
# type. The only text of a prompt that changes in place. What would overwrite it unseen is refused by
# optimistic locking (lock_version): a change carries the lock_version the admin's page has, and
# ActiveRecord::StaleObjectError is raised when another admin saved the draft since.
# == Schema Information
#
# Table name: ai_prompt_drafts
#
#  id            :bigint           not null, primary key
#  prompt_id     :bigint           not null
#  updated_by_id :bigint
#  content       :text             not null
#  editor_ids    :bigint           default([]), not null, is an Array
#  lock_version  :integer          default(0), not null
#  created_at    :datetime         not null
#  updated_at    :datetime         not null
#
module Ai
  class PromptDraft < ApplicationRecord
    self.table_name = "ai_prompt_drafts"

    belongs_to :prompt, class_name: "Ai::Prompt", inverse_of: :draft
    belongs_to :updated_by, class_name: "User", optional: true

    # The admins who changed the draft since the last publication.
    def editors
      User.where(id: editor_ids)
    end

    # When an admin saved it last, nil when nobody has since it was created.
    def saved_at
      updated_at if lock_version.positive?
    end

    def unpublished_changes?
      content != prompt.live_content
    end

    # Saves the draft as the admin typed it. lock_version: the draft the admin's change is based on.
    # Saving the text the draft has already is no conflict: the checks view writes a draft written
    # otherwise the same way on every page.
    # keep_overwritten: the admin chose their change over the other admin's, which is backed up first.
    def save_typed!(content, by:, lock_version:, keep_overwritten: false)
      transaction do
        lock!
        return self if content == self.content

        verify_lock_version!(lock_version)
        back_up!("conflict", by: updated_by) if keep_overwritten
        write!(content, by:)
      end
    end

    # Replaces the draft with a version (cause restore) or with the live version (discard).
    # The draft is backed up first.
    def replace!(content, cause:, by:)
      transaction do
        lock!
        back_up!(cause, by:)
        write!(content, by:)
      end
    end

    # Saves the draft as a named version. lock_version as in save_typed!: the admin names the draft they saw.
    def save_as_version!(name, by:, lock_version:)
      transaction do
        lock!
        verify_lock_version!(lock_version)
        prompt.versions.create!(content:, kind: "named", name:, author: by)
      end
    end

    # Raises ActiveRecord::StaleObjectError, as a save would, when the draft is not the one the admin saw.
    def verify_lock_version!(expected)
      raise ActiveRecord::StaleObjectError.new(self, "use") if lock_version != expected
    end

    # The draft was published: nobody has changed it since. Leaves the lock alone, the draft did not change.
    def published!
      update_columns(editor_ids: [])
    end

    private

    # The live version is a version already.
    def back_up!(cause, by:)
      prompt.versions.back_up!(content, cause:, author: by) if unpublished_changes?
    end

    def write!(content, by:)
      return self if content == self.content

      editors = content == prompt.live_content ? [] : editor_ids | [ by&.id ].compact
      update!(content:, updated_by: by, editor_ids: editors)
    end
  end
end
