require "test_helper"
require Rails.root.join("db/migrate/20261204100600_move_generatechecks_checks_to_snapshot_checks")

class MoveGeneratechecksChecksToSnapshotChecksTest < ActiveSupport::TestCase
  PROMPT = Rails.root.join("db/seeds/fixtures/ai_prompt_generatechecks.md").read

  test "moves the checks dictionary of each generatechecks snapshot to its checks, and back" do
    imported = Ai::PromptSnapshot.create!(prompt_name: "generatechecks", content: PROMPT, reason: "imported")
    unknown_line = Ai::PromptSnapshot.create!(prompt_name: "generatechecks", content: "#{PROMPT}\nSeverity: high", reason: "manual")
    moderation = Ai::PromptSnapshot.create!(prompt_name: "moderatecomments", content: PROMPT, reason: "manual")

    migrate(:up)

    assert_equal [ 14, true ], [ imported.reload.checks.size, imported.content.end_with?("{{ CHECKS }}") ]
    assert_equal [ "#{PROMPT}\nSeverity: high", [] ], [ unknown_line.reload.content, unknown_line.checks ]
    assert_equal [ PROMPT, [] ], [ moderation.reload.content, moderation.checks ]

    migrate(:down)

    # the prompt as the playground writes it, see Ai::PromptCheckTest
    assert_equal [ Ai::PromptCheck.expand(*Ai::PromptCheck.extract(PROMPT)), [] ], [ imported.reload.content, imported.checks ]
  end

  private

  def migrate(direction)
    ActiveRecord::Migration.suppress_messages { MoveGeneratechecksChecksToSnapshotChecks.new.migrate(direction) }
  end
end
