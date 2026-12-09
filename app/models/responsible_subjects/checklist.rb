# The lines of the checklist BasicActivation and ProActivation print before changing anything: every record the
# activation touches in the portal and in Triage, whether it exists or is new, and what the activation does with it.
# A record that stops the activation is marked ✗, validate! explains why.
#
#   municipality               exists  Zázrivá (7), Žilinský kraj, inactive, archived, … → reuse, activated at the end
#   group                      exists  Zázrivá (8) → ✗ already exists
module ResponsibleSubjects::Checklist
  PROBLEM = "✗ see the problems below"

  private

  def checklist_line(record, state, description, action)
    "  #{record.ljust(27)}#{state.ljust(8)}#{description} → #{action}"
  end
end
