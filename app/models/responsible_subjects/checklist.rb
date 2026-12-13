# The checklist BasicActivation and ProActivation print before changing anything (plan): the verdict first, then every
# record the activation touches in the portal and in Triage under a heading of its kind, what the activation does with
# it, the attributes it sets (old → new, or the value of a new record), those to change by hand in Triage, and a link to
# the record in the portal or Triage of the environment it runs in (APP_HOST, TRIAGE_ZAMMAD_PUBLIC_URL or
# TRIAGE_ZAMMAD_URL). It ends with what stops the activation and what to change by hand in Triage after it.
#
#   Zázrivá, Žilinský kraj: ✗ cannot be activated, 1 problem
#
#   Portal
#     ✓ municipality
#         Zázrivá (7), archived, 11 issues
#         → reuse
#             active    false → true
#             archived  true → false
#     ...
#
# A heading with one record shows its icon, one with several shows each record's and the most serious one.
module ResponsibleSubjects::Checklist
  ICONS = { stop: "✗", fix: "⚠", ok: "✓", new: "+", left: "·" }.freeze
  # the heading of several records shows the last of their statuses in this order
  SEVERITY = %i[left new ok fix stop].freeze
  LEGEND = "✓ ok   + new   · left as it is   ⚠ check it, or change it by hand in Triage   ✗ stops the activation".freeze
  # the issues listed by their links, the others are only counted
  ISSUE_LINKS_LIMIT = 20

  def self.format_value(value)
    case value
    when nil, "", [] then "none"
    when Array then value.join(", ")
    else value.to_s
    end
  end

  # the value of an attribute of a new record
  Value = Data.define(:attribute, :value) do
    def to_s = "#{attribute} #{ResponsibleSubjects::Checklist.format_value(value)}"
    def render(width) = "#{attribute.ljust(width)}  #{ResponsibleSubjects::Checklist.format_value(value)}"
  end

  # an attribute of an existing record, from its current value to the one it gets
  Change = Data.define(:attribute, :from, :to) do
    def to_s = "#{attribute} #{values}"
    def render(width) = "#{attribute.ljust(width)}  #{values}"

    private

    def values
      "#{ResponsibleSubjects::Checklist.format_value(from)} → #{ResponsibleSubjects::Checklist.format_value(to)}"
    end
  end

  # what to do that is not setting an attribute, e.g. deleting the record
  Step = Data.define(:text) do
    def attribute = ""
    def to_s = text
    def render(_width) = text
  end

  # change (Value, Change or Step) to make by hand in Triage on record, e.g. "group Zázrivá (8)"
  Fix = Data.define(:record, :link, :change) do
    def to_s = "#{record}: #{change}"
  end

  # one record: status (a key of ICONS), action (one or more lines), changes the activation makes, fixes by hand,
  # details (e.g. the links of issues)
  Entry = Data.define(:status, :description, :action, :link, :changes, :fixes, :details) do
    def initialize(status:, action:, description: nil, link: nil, changes: [], fixes: [], details: [])
      super(status:, description:, action:, link:, changes:, fixes:, details:)
    end
  end

  Heading = Data.define(:title, :entries) do
    def status = entries.map(&:status).max_by { SEVERITY.index(_1) }
  end

  private

  # title: e.g. "Zázrivá, Žilinský kraj", sections: { "Portal" => [ Heading ], "Triage" => [ Heading ] }
  def render_checklist(title, sections, problems:, fixes:)
    lines = [ "#{title}: #{checklist_verdict(problems, fixes)}" ]
    sections.each do |area, headings|
      next if headings.compact.empty?

      lines << "" << area
      headings.compact.each { lines.concat(render_heading(_1)) }
    end
    lines << "" << LEGEND
    if problems.any?
      lines << "" << "Stops the activation:"
      lines.concat(problems.map { "  - #{_1}" })
    end
    if fixes.any?
      lines << "" << "Change by hand in Triage after the activation:"
      lines.concat(fixes.map { "  - #{_1}#{"  ↗ #{_1.link}" if _1.link}" })
    end
    lines
  end

  def checklist_verdict(problems, fixes)
    if problems.any?
      "✗ cannot be activated, #{problems.size} #{problems.one? ? "problem" : "problems"}"
    elsif fixes.any?
      "⚠ ready, then change #{fixes.size} #{fixes.one? ? "thing" : "things"} by hand in Triage"
    else
      "✓ ready"
    end
  end

  def render_heading(heading)
    lines = [ "  #{ICONS.fetch(heading.status)} #{heading.title}" ]
    if heading.entries.one?
      lines.concat(render_entry(heading.entries.first, indent: 6, icon: false))
    else
      heading.entries.each { lines.concat(render_entry(_1, indent: 6, icon: true)) }
    end
    lines
  end

  def render_entry(entry, indent:, icon:)
    first = " " * indent
    inner = icon ? "#{first}  " : first
    lines = []
    lines << "#{first}#{"#{ICONS.fetch(entry.status)} " if icon}#{entry.description}" if entry.description || icon
    lines << "#{inner}↗ #{entry.link}" if entry.link
    lines.concat(Array(entry.action).map { "#{inner}→ #{_1}" })

    width = (entry.changes + entry.fixes.map(&:change)).map { _1.attribute.length }.max.to_i
    lines.concat(entry.changes.map { "#{inner}    #{_1.render(width)}" })
    lines.concat(entry.fixes.map { "#{inner}    #{_1.change.render(width)}   ⚠ by hand" })
    lines.concat(entry.details.map { "#{inner}    #{_1}" })
    lines
  end

  def checklist_entry(status, description = nil, **options)
    Entry.new(status:, description:, **options)
  end

  # the heading, nil without entries; plural: the title of several entries
  def checklist_heading(title, entries, plural: "#{title}s")
    entries = Array(entries).compact
    Heading.new(title: entries.many? ? plural : title, entries:) if entries.any?
  end

  # of an existing record in Triage, changes: what the activation sets on it
  def reuse_action(changes)
    changes.any? ? "reuse, set as the activation would create it" : "reuse, no changes will happen"
  end

  # the attributes of record that the activation changes
  def attribute_changes(record, attributes)
    attributes.filter_map { |attribute, value| Change.new(attribute.to_s, record.public_send(attribute), value) if record.public_send(attribute) != value }
  end

  # the page of the portal, e.g. portal_link(:admin_user_url, user), params: those of its URL
  def portal_link(route, *arguments, **params)
    Rails.application.routes.url_helpers.public_send(route, *arguments, **params, **ActionMailer::Base.default_url_options)
  end

  # the record in the Triage admin, target: users, groups, trigger, organizations or roles
  def triage_link(target, id)
    helpers = ApplicationController.helpers
    helpers.triage_url(helpers.triage_manage_path(target, id)) if id.present?
  end
end
