require "test_helper"

class Issues::StateCountsTest < ActiveSupport::TestCase
  NOT_IN_TRIAGE = { triage_external_id: nil, resolution_external_id: nil }.freeze

  test "counts the issues by their state, the most frequent first, those without a state last" do
    issues(:one).update_columns(state_id: issues_states(:resolved).id)
    issues(:two).update_columns(state_id: issues_states(:resolved).id)
    issues(:sent_to_responsible).update_columns(state_id: issues_states(:waiting).id)
    issues(:resolved_by_responsible).update_columns(state_id: nil)

    counts = Issues::StateCounts.new(Issue.where(id: issues(:one, :two, :sent_to_responsible, :resolved_by_responsible)))

    assert_not_predicate counts, :archived?
    assert_equal [ [ "Vyriešený", 2, nil ], [ "Čakajúci", 1, nil ], [ nil, 1, nil ] ],
      counts.rows.map { [ it.state&.name, it.count, it.to_import ] }
    assert_equal 4, counts.total
  end

  test "counts an archived municipality's issues by the state they had and those to import into Triage" do
    archived = issues_states(:archived).id
    resolved = issues_states(:resolved).id
    # created since 2020 and not in Triage: to import
    issues(:one).update_columns(state_id: archived, archived_state_id: resolved, created_at: Time.zone.local(2020, 1, 1), **NOT_IN_TRIAGE)
    issues(:two).update_columns(state_id: archived, archived_state_id: issues_states(:waiting).id, created_at: Time.zone.local(2023, 5, 1),
      **NOT_IN_TRIAGE)
    # created before 2020, stays only in the portal
    issues(:legacy1).update_columns(state_id: archived, archived_state_id: resolved, created_at: Time.zone.local(2019, 12, 31, 23, 59),
      **NOT_IN_TRIAGE)
    # already in Triage
    issues(:praise).update_columns(state_id: archived, archived_state_id: resolved, created_at: Time.zone.local(2024, 1, 1))
    # archived without the state it had
    issues(:sent_to_responsible).update_columns(state_id: archived, archived_state_id: nil, created_at: Time.zone.local(2021, 1, 1),
      **NOT_IN_TRIAGE)
    # not archived, counted by its state
    issues(:legacy_discussion_closed).update_columns(state_id: issues_states(:in_progress).id, created_at: Time.zone.local(2022, 1, 1),
      **NOT_IN_TRIAGE)

    issues = Issue.where(id: issues(:one, :two, :legacy1, :praise, :sent_to_responsible, :legacy_discussion_closed))
    counts = Issues::StateCounts.new(issues, archived: true)

    assert_predicate counts, :archived?
    assert_equal [ [ "Vyriešený", 3, 1 ], [ "Archivovaný", 1, 1 ], [ "Čakajúci", 1, 1 ], [ "V riešení", 1, 1 ] ],
      counts.rows.map { [ it.state.name, it.count, it.to_import ] }
    assert_equal 6, counts.total
    assert_equal 4, counts.to_import_total
  end

  test "has no rows without issues" do
    counts = Issues::StateCounts.new(Issue.none, archived: true)

    assert_empty counts.rows
    assert_equal 0, counts.total
    assert_equal 0, counts.to_import_total
  end
end
