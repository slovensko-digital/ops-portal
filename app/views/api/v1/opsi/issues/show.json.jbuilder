json.id @issue.id
json.url issue_url(@issue)
json.title @issue.title
json.issue_type @issue.issue_type
json.public @issue.publicly_visible?
json.archived(@issue.archived? || false)
json.process @issue.triage_process? ? "triage" : "resolution"
json.state do
  json.key @issue.state.key
  json.name @issue.state.name
end
json.responsible_subject @issue.responsible_subject&.subject_name
json.municipality @issue.municipality.name
json.municipality_district @issue.municipality_district&.name
json.category @issue.category&.name
json.subcategory @issue.subcategory&.name
json.subtype @issue.subtype&.name
json.comments_count @issue.comments_count
json.likes_count @issue.likes_count
json.discussion_closed @issue.discussion_closed
json.triage_identifier @issue.triage_external_id
json.resolution_identifier @issue.resolution_external_id
json.created_at @issue.created_at
json.resolution_started_at @issue.resolution_started_at
json.responsible_subject_last_contact_at @issue.responsible_subject_last_contact_at
json.last_activity_at @issue.last_activity_at
json.updated_at @issue.updated_at
# Where Opsi reads the rest: the triage ticket (T-) and the resolution ticket (R-) in Triage, through its Opsi API.
json.links({ triage_ticket: @issue.triage_external_id, resolution_ticket: @issue.resolution_external_id }.compact.transform_values do |id|
  { id: id, api: URI.join(ENV.fetch("TRIAGE_ZAMMAD_URL"), "api/v1/opsi/tickets/#{id}").to_s }
end)
json.activities @activities do |activity|
  json.extract! activity, :id, :kind, :created_at, :edited_at, :author,
    :public, :hidden, :auto_hidden, :hidden_reason, :triage_identifier,
    :verification_status, :published, :resolves_issue, :change_type, :responsible_subject
end
