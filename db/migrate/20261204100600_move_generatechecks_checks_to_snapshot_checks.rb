# The checks of the generatechecks prompt are edited one by one in the playground: each snapshot
# keeps them in its checks column, its content has {{ CHECKS }} where the checks dictionary was.
# A snapshot whose dictionary has a line Ai::PromptCheck does not know is left as it is.
#
# Uses Ai::PromptCheck, the parser of the dictionary, so the snapshots are split the way the
# playground writes the checks back.
class MoveGeneratechecksChecksToSnapshotChecks < ActiveRecord::Migration[8.1]
  class Snapshot < ActiveRecord::Base
    self.table_name = "ai_prompt_snapshots"
  end

  def up
    snapshots.where("checks = '[]'::jsonb").find_each do |snapshot|
      content, checks = Ai::PromptCheck.extract(snapshot.content)
      snapshot.update_columns(content:, checks:) if content
    end
  end

  def down
    snapshots.where("checks <> '[]'::jsonb").find_each do |snapshot|
      snapshot.update_columns(content: Ai::PromptCheck.expand(snapshot.content, snapshot.checks), checks: [])
    end
  end

  private

  def snapshots
    Snapshot.where(prompt_name: "generatechecks")
  end
end
