# Asserts on the checklist of ResponsibleSubjects::BasicActivation and ProActivation (ResponsibleSubjects::Checklist)
module ChecklistHelper
  # the entry under the heading (its title, or the title of several) whose description includes description
  def checklist_entry(activation, heading, description = nil)
    entries = activation.send(:checklist_sections).values.flatten.compact
      .select { [ heading, "#{heading}s" ].include?(_1.title) }.flat_map(&:entries)
    entry = entries.find { description.nil? || _1.description.to_s.include?(description) }
    assert entry, "No #{heading} entry with #{description.inspect} in:\n#{activation.plan.join("\n")}"
    entry
  end

  # the entry in status (:new, :ok, :left, :fix, :stop) whose action includes action; changes and fixes are the
  # whole lists of what the activation changes and what to change by hand, as text
  def assert_entry(activation, heading, description, status, action = nil, changes: nil, fixes: nil)
    entry = checklist_entry(activation, heading, description)
    plan = "\n#{activation.plan.join("\n")}"
    assert_equal status, entry.status, "Status of the #{heading} entry #{description.inspect}#{plan}"
    assert_includes Array(entry.action).join("\n"), action, plan if action
    assert_equal changes, entry.changes.map(&:to_s), plan if changes
    assert_equal fixes, entry.fixes.map { _1.change.to_s }, plan if fixes
    entry
  end
end
