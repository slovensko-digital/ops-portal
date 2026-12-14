# The issues of a municipality, a city part or a responsible subject counted by state, on its admin page.
#
# An archived municipality's or city part's issues are all in state Archivovaný (archived), so they are counted by
# original state, the one they had (archived_state), next to how many of them its activation has to import into
# Triage first (Issue.to_import_into_triage, see ResponsibleSubjects::MunicipalitySetup).
class Issues::StateCounts
  # state nil: issues without a state; to_import nil: not counted. The most frequent first, by name when as frequent.
  Row = Data.define(:state, :count, :to_import)

  attr_reader :rows

  def initialize(issues, archived: false)
    @archived = archived
    state_id = Arel.sql(archived ? Issue::ORIGINAL_STATE_ID_SQL : "issues.state_id")
    counts = issues.group(state_id).count
    to_import = archived ? issues.to_import_into_triage.group(state_id).count : {}
    states = Issues::State.where(id: counts.keys).index_by(&:id)

    @rows = counts.map { |id, count| Row.new(states[id], count, (to_import.fetch(id, 0) if archived)) }
      .sort_by { |row| [ -row.count, row.state ? 0 : 1, I18n.transliterate(row.state&.name.to_s) ] }
  end

  def archived?
    @archived
  end

  def total
    rows.sum(&:count)
  end

  def to_import_total
    rows.sum { it.to_import.to_i }
  end
end
