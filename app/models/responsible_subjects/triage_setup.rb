# The Triage setup of a municipality shared by BasicActivation, ProActivation, ProUpgrade and ProDowngrade: the responsible subject user, the
# group of the agent (volunteer) who reviews the municipality's tickets, and the 700 trigger assigning new portal
# tickets from the municipality, and tickets moved to the responsible subject later, to the group, the agent and the
# responsible subject. So the same agent always handles the responsible subject's tickets. A municipality with city parts
# (Banská Bystrica, Trenčín) is covered as a whole: the trigger matches the tickets of each of its city parts too,
# see trigger_municipality_values.
#
# An activation reuses the group and the 700 trigger a municipality activated before left in Triage, groups can't be
# deleted in Triage: it sets them as it would create them (group_update, trigger_changes), gives the agent and the
# Portal Tech Account role access to the group. The municipality's other active 700 triggers (e.g. of another agent)
# still assign its tickets, they are a warning to resolve by hand, triage_setup_fixes lists them.
#
# Expects name, triage_agent_email and @client (ZammadApiClient with an admin token), and city_parts (the municipality's
# MunicipalityDistricts) when it creates or sets up the trigger.
module ResponsibleSubjects::TriageSetup
  include ResponsibleSubjects::Checklist

  GROUP_EMAIL_ADDRESS = "podnety@triaz.odkazprestarostu.sk"
  PORTAL_TECH_ACCOUNT_ROLE = "Portal Tech Account"
  AGENT_ROLE = "Agent"
  TRIGGER_NAME_PREFIX = "700 - Priradenie podnetu skupine"
  # the names of the 700 trigger's actions in the checklist
  TRIGGER_ACTIONS = {
    "ticket.group_id" => "set group",
    "ticket.owner_id" => "set owner",
    "ticket.responsible_subject" => "set responsible subject"
  }.freeze
  # the names of the group's attributes in the checklist
  GROUP_ATTRIBUTE_NAMES = {
    active: "active",
    email_address_id: "email address",
    follow_up_possible: "follow-up possible",
    follow_up_assignment: "assignment after follow-up"
  }.freeze

  def agent
    @agent ||= @client.find_user_by_email(triage_agent_email) if triage_agent_email.present?
  end

  def trigger_name
    "#{TRIGGER_NAME_PREFIX} #{name} #{agent_name}"
  end

  # the ticket.address_municipality of the municipality's tickets the 700 trigger matches: of each city part
  # ("Trenčín::Trenčín - Juh", see ZammadApiClient#build_ticket_municipality), then of the municipality itself
  def trigger_municipality_values
    [ *city_parts.map { "#{name}::#{_1.name}" }, name ]
  end

  private

  # the responsible subject user, the group, the agent and the 700 trigger, existing or new, with what the activation
  # changes and what to change by hand, see ResponsibleSubjects::Checklist
  def triage_headings(responsible_subject)
    [
      responsible_subject_user_heading(responsible_subject),
      group_heading,
      agent_heading,
      trigger_heading
    ]
  end

  def responsible_subject_user_heading(responsible_subject)
    # importing the issues creates it when they have comments of the responsible subject
    entry = if responsible_subject&.external_id.present?
      checklist_entry(:ok, "Triage user #{responsible_subject.external_id}", link: triage_link(:users, responsible_subject.external_id),
        action: "reuse, the responsible subject already has it")
    else
      checklist_entry(:new, action: "create", changes: [ Value.new("name", name), Value.new("role", "Zodpovedný Subjekt") ])
    end
    checklist_heading("responsible subject user", entry)
  end

  def group_heading
    entry = if triage_group
      changes = group_changes + role_access_changes
      checklist_entry(:ok, "#{name} (#{triage_group.id})", link: triage_link(:groups, triage_group.id), action: reuse_action(changes), changes:)
    elsif name.present?
      checklist_entry(:new, action: "create", changes: [
        Value.new("name", name),
        Value.new("email address", group_email_address_id ? GROUP_EMAIL_ADDRESS : "none"),
        Value.new("access of role #{PORTAL_TECH_ACCOUNT_ROLE}", "full")
      ])
    end
    checklist_heading("group", entry)
  end

  def agent_heading
    entry = if agent.nil? || agent_errors.any?
      checklist_entry(:stop, ("#{agent_name} (#{agent.id}), #{triage_agent_email}" if agent) || triage_agent_email.presence || "TRIAGE_ZAMMAD_AGENT_EMAIL missing",
        link: (triage_link(:users, agent.id) if agent), action: agent_errors)
    else
      description = "#{agent_name} (#{agent.id}), #{triage_agent_email}"
      link = triage_link(:users, agent.id)
      if triage_group && agent_has_group?
        checklist_entry(:ok, description, link:, action: "no changes, has full access to group #{name}")
      else
        checklist_entry(:ok, description, link:, action: triage_group ? "gets access to the existing group" : "gets access to the new group",
          changes: [ Change.new("access to group #{name}", (agent_group_access if triage_group), "full") ])
      end
    end
    checklist_heading("agent", entry)
  end

  def trigger_heading
    entries = if existing_trigger.nil?
      if agent
        attributes = trigger_attributes(triage_group&.id || "the new group", existing_responsible_subject&.id || "the new responsible subject")
        [ checklist_entry(:new, trigger_name, action: "create", changes: [
          Value.new("conditions", describe_trigger_condition(attributes[:condition])),
          *attributes[:perform].map { |key, value| Value.new("action: #{TRIGGER_ACTIONS.fetch(key, key)}", trigger_action_label(key, value)) }
        ]) ]
      end
    else
      triggers_for_municipality.map do |trigger|
        description = "#{trigger["name"]} (#{trigger["id"]})"
        link = triage_link(:trigger, trigger["id"])
        if trigger == existing_trigger
          changes = trigger_changes(nil, nil)
          checklist_entry(:ok, description, link:, action: reuse_action(changes), changes:)
        else
          other_trigger_entry(trigger, link)
        end
      end
    end
    checklist_heading("700 trigger", entries)
  end

  # what to resolve by hand in Triage (ResponsibleSubjects::Checklist::Fix): the municipality's other active 700
  # triggers, the activation leaves them as they are
  def triage_setup_fixes
    other_trigger_fixes
  end

  # the group sends the emails of the municipality's tickets from it, PreActivation leaves it without one until the
  # activation
  def group_email_address_id
    triage_email_address&.dig("id")
  end

  # the attributes of the existing group that differ from those of a new one, the activation sets them
  def group_update
    return {} unless triage_group

    { email_address_id: group_email_address_id, **ZammadApiClient::GROUP_ATTRIBUTES }
      .reject { |attribute, value| triage_group.public_send(attribute) == value }
  end

  def group_changes
    group_update.map do |attribute, value|
      if attribute == :email_address_id
        Change.new("email address", "id #{triage_group.email_address_id || "none"}", value ? "#{GROUP_EMAIL_ADDRESS} (id #{value})" : "none")
      else
        Change.new(GROUP_ATTRIBUTE_NAMES.fetch(attribute), triage_group.public_send(attribute), value)
      end
    end
  end

  # the Portal Tech Account role, which the portal's API token has, needs full access to an existing group too
  def role_access_changes
    return [] if triage_group.nil? || portal_tech_account_role.nil? || role_has_group?

    [ Change.new("access of role #{PORTAL_TECH_ACCOUNT_ROLE}", portal_tech_account_role.dig("group_ids", triage_group.id.to_s), "full") ]
  end

  def role_has_group?
    Array(portal_tech_account_role&.dig("group_ids", triage_group.id.to_s)).include?("full")
  end

  def agent_has_group?
    Array(agent_group_access).include?("full")
  end

  def agent_group_access
    agent.groups.to_h.transform_keys(&:to_s)[name]
  end

  # the existing 700 trigger the activation reuses: the one named trigger_name, otherwise the first of the municipality
  def existing_trigger
    triggers_for_municipality.find { _1["name"] == trigger_name } || triggers_for_municipality.first
  end

  # the municipality's 700 triggers other than the reused one, e.g. of another agent
  def other_triggers
    triggers_for_municipality - [ existing_trigger ].compact
  end

  # an active one still assigns the municipality's tickets, a warning to resolve by hand, the activation leaves it as
  # it is, an inactive one is only listed
  def other_trigger_entry(trigger, link)
    owner = trigger_action_label("ticket.owner_id", trigger.dig("perform", "ticket.owner_id"))
    description = [ "#{trigger["name"]} (#{trigger["id"]})", (trigger["active"] ? "active" : "inactive"), ("owner #{owner}" if owner) ].compact.join(", ")
    if trigger["active"]
      checklist_entry(:fix, description, link:, action: "another 700 trigger of #{name}, the activation leaves it as it is",
        fixes: other_trigger_fixes.select { _1.link == link })
    else
      checklist_entry(:left, description, link:, action: "another 700 trigger of #{name}, inactive, left as it is")
    end
  end

  def other_trigger_fixes
    other_triggers.select { _1["active"] }.map do
      Fix.new("700 trigger #{_1["name"].inspect} (#{_1["id"]})", triage_link(:trigger, _1["id"]),
        Step.new("still assigns tickets from #{name}, resolve it (delete or deactivate it), trigger #{existing_trigger["id"]} is the one the activation sets up"))
    end
  end

  # what differs in the existing 700 trigger from the one the activation would create, it sets it as it would create
  # it. responsible_subject_id and group_id: the ones the trigger points to, nil before they exist, the existing
  # responsible subject's (MunicipalitySetup) and group's then
  def trigger_changes(responsible_subject_id, group_id)
    return [] if existing_trigger.nil? || agent.nil?

    responsible_subject_id ||= existing_responsible_subject&.id || "the new responsible subject"
    group_id ||= triage_group&.id || "the new group"
    expected = trigger_attributes(group_id, responsible_subject_id).deep_stringify_keys

    changes = []
    changes << Change.new("active", existing_trigger["active"], true) unless existing_trigger["active"]
    changes << Change.new("name", existing_trigger["name"], trigger_name) if existing_trigger["name"] != trigger_name
    changes.concat(trigger_condition_changes(expected["condition"]))
    expected["perform"].each do |key, value|
      current = existing_trigger.dig("perform", key)
      changes << Change.new("action: #{TRIGGER_ACTIONS.fetch(key, key)}", trigger_action_label(key, current), trigger_action_label(key, value)) if current != value
    end
    %w[disable_notification activator execution_condition_mode].each do |key|
      changes << Change.new(key, existing_trigger[key], expected[key]) if existing_trigger[key] != expected[key]
    end
    changes
  end

  # only the responsible subject and the municipalities (e.g. without the city parts) when that is all that differs,
  # otherwise the whole conditions
  def trigger_condition_changes(expected)
    current = existing_trigger["condition"]
    return [] if current == expected

    current_responsible_subject = trigger_condition_responsible_subject(current)
    current_municipalities = municipality_condition_values(current)
    same_but_values = current_responsible_subject &&
      trigger_condition(current_responsible_subject["value"], current_municipalities).deep_stringify_keys == current
    return [ Change.new("conditions", describe_trigger_condition(current), describe_trigger_condition(expected)) ] unless same_but_values

    changes = []
    expected_responsible_subject = trigger_condition_responsible_subject(expected)
    if current_responsible_subject != expected_responsible_subject
      changes << Change.new("condition: responsible subject is", responsible_subject_label(current_responsible_subject),
        responsible_subject_label(expected_responsible_subject))
    end
    if current_municipalities != trigger_municipality_values
      changes << Change.new("condition: address municipality is", current_municipalities.join(", "), trigger_municipality_values.join(", "))
    end
    changes
  end

  # "(ticket.action is create AND ticket.address_municipality is Nižná) OR (…)", of the nested expert mode condition
  # and of the flat one of older triggers ({ "ticket.address_municipality" => { "operator" => "is", … } })
  def describe_trigger_condition(condition)
    condition = condition.deep_stringify_keys if condition.is_a?(Hash)
    return condition.to_json unless condition.is_a?(Hash)

    if condition.key?("conditions")
      condition["conditions"].map do |nested|
        described = describe_trigger_condition(nested)
        nested.is_a?(Hash) && Array(nested["conditions"]).many? ? "(#{described})" : described
      end.join(" #{condition["operator"]} ")
    elsif condition.key?("name")
      [ condition["name"], condition["operator"], describe_trigger_condition_value(condition["value"]) ].compact_blank.join(" ")
    else
      condition.map { |name, nested| [ name, nested["operator"], describe_trigger_condition_value(nested["value"]) ].compact_blank.join(" ") }.join(" AND ")
    end
  end

  def describe_trigger_condition_value(value)
    Array(value).map { _1.is_a?(Hash) ? responsible_subject_label(_1) : _1.to_s }.join(", ")
  end

  # { "label" => "Nižná", "value" => 30 } of the condition "ticket.responsible_subject is", nil when it has none
  def trigger_condition_responsible_subject(condition)
    return unless condition.is_a?(Hash)
    return condition["conditions"].lazy.filter_map { trigger_condition_responsible_subject(_1) }.first if condition.key?("conditions")

    Array(condition["value"]).first if condition["name"] == "ticket.responsible_subject" && condition["operator"] == "is"
  end

  def trigger_action_label(key, action)
    return if action.nil?

    case key
    when "ticket.group_id" then action["value"] == triage_group&.id ? "#{name} (#{action["value"]})" : action["value"]
    when "ticket.owner_id" then action["value"] == agent.id ? "#{agent_name} (#{agent.id})" : action["value"]
    when "ticket.responsible_subject" then responsible_subject_label(action["value"])
    else action.to_json
    end
  end

  # "Nižná (30)" of { "label" => "Nižná", "value" => 30 }, the value alone when it is not an id yet
  def responsible_subject_label(value)
    return value.to_json unless value.is_a?(Hash)

    value["value"].is_a?(Integer) ? "#{value["label"]} (#{value["value"]})" : value["value"].to_s
  end

  def triage_email_address
    @triage_email_address = @client.find_email_address(GROUP_EMAIL_ADDRESS) unless defined?(@triage_email_address)
    @triage_email_address
  end

  def portal_tech_account_role
    @portal_tech_account_role = @client.find_role_by_name(PORTAL_TECH_ACCOUNT_ROLE) unless defined?(@portal_tech_account_role)
    @portal_tech_account_role
  end

  def triage_group
    @triage_group = @client.find_group_by_name(name) if !defined?(@triage_group) && name.present?
    @triage_group
  end

  def agent_errors
    if agent.nil?
      [ "Triage agent #{triage_agent_email.inspect} does not exist" ]
    elsif !Array(agent.roles).include?(AGENT_ROLE)
      [ "Triage user #{triage_agent_email} (#{agent_name}) is not an agent" ]
    else
      []
    end
  end

  # for a municipality activated now, an existing group and 700 trigger are reused, see reuse_or_create_group!
  def new_triage_setup_errors
    errors = []
    errors << "Triage email address #{GROUP_EMAIL_ADDRESS} does not exist" unless triage_email_address
    errors << "Triage role #{PORTAL_TECH_ACCOUNT_ROLE} does not exist" unless portal_tech_account_role
    errors
  end

  # for a municipality activated before, its group and 700 trigger stay as they are
  def existing_triage_setup_errors
    errors = []
    errors << "Triage group #{name} does not exist" unless triage_group
    errors << "Triage 700 trigger for #{name} does not exist" if triggers_for_municipality.empty?
    errors
  end

  def create_triage_responsible_subject!(responsible_subject)
    return @log.call("Triage: responsible subject user #{responsible_subject.external_id} reused") if responsible_subject.external_id.present?

    responsible_subject.update!(external_id: @client.create_responsible_subject!(responsible_subject))
    @log.call("Triage: responsible subject user #{responsible_subject.external_id}")
  end

  # the existing group's id, set as the activation would create it, or the new one's
  def reuse_or_create_group!
    return create_group! unless triage_group

    if group_update.any?
      @client.update_group!(triage_group.id, group_update)
      @log.call("Triage: existing group #{triage_group.id} reused, #{group_changes.join(", ")}")
    else
      @log.call("Triage: existing group #{triage_group.id} reused")
    end
    unless role_has_group?
      @client.add_group_to_role!(PORTAL_TECH_ACCOUNT_ROLE, triage_group.id)
      @log.call("Triage: group #{triage_group.id} accessible to role #{PORTAL_TECH_ACCOUNT_ROLE}")
    end
    unless agent_has_group?
      @client.add_user_to_group(agent.id, name)
      @log.call("Triage: agent #{agent_name} added to the group")
    end
    triage_group.id
  end

  def create_group!
    group_id = @client.create_group!(name, email_address_id: group_email_address_id)
    @client.add_group_to_role!(PORTAL_TECH_ACCOUNT_ROLE, group_id)
    @log.call("Triage: group #{group_id}, accessible to role #{PORTAL_TECH_ACCOUNT_ROLE}")

    @client.add_user_to_group(agent.id, name)
    @log.call("Triage: agent #{agent_name} added to the group")

    group_id
  end

  # the existing trigger set as the activation would create it, or a new one
  def reuse_or_create_trigger!(group_id, responsible_subject)
    return create_trigger!(group_id, responsible_subject) unless existing_trigger

    changes = trigger_changes(responsible_subject.id, group_id)
    if changes.any?
      @client.update_trigger!(existing_trigger["id"], trigger_attributes(group_id, responsible_subject.id))
      @log.call("Triage: existing trigger #{existing_trigger["id"]} reused, changed #{changes.map(&:attribute).join(", ")}")
    else
      @log.call("Triage: existing trigger #{existing_trigger["id"]} reused")
    end
  end

  def create_trigger!(group_id, responsible_subject)
    @client.create_trigger!(trigger_attributes(group_id, responsible_subject.id))
    @log.call("Triage: trigger #{trigger_name}")
  end

  def trigger_attributes(group_id, responsible_subject_id)
    {
      name: trigger_name,
      condition: trigger_condition(responsible_subject_id, trigger_municipality_values),
      perform: {
        "ticket.group_id" => { "value" => group_id },
        "ticket.owner_id" => { "pre_condition" => "specific", "value" => agent.id },
        "ticket.responsible_subject" => { "value" => { "value" => responsible_subject_id, "label" => name } }
      },
      disable_notification: true,
      note: "#{TRIGGER_NAME_PREFIX} #{name}",
      activator: "action",
      execution_condition_mode: "selective",
      active: true
    }
  end

  # Zammad expert mode: a new ticket from the municipality (municipalities: trigger_municipality_values), or a ticket
  # whose responsible subject was changed to it
  def trigger_condition(responsible_subject_id, municipalities)
    {
      "operator" => "OR",
      "conditions" => [
        {
          "operator" => "AND",
          "conditions" => [
            # Zammad matches the action only as a string, the trigger never fires with [ "create" ]
            { "name" => "ticket.action", "operator" => "is", "value" => "create" },
            { "name" => "ticket.process_type", "operator" => "is", "value" => [ "portal_issue_verification", "portal_issue_triage" ] },
            { "name" => "ticket.address_municipality", "operator" => "is", "value" => municipalities }
          ]
        },
        {
          "operator" => "AND",
          "conditions" => [
            { "name" => "ticket.responsible_subject", "operator" => "has changed", "value" => [] },
            { "name" => "ticket.responsible_subject", "operator" => "is", "value" => [ { "label" => name, "value" => responsible_subject_id } ] }
          ]
        }
      ]
    }
  end

  def triggers_for_municipality
    return [] if name.blank?

    @triggers_for_municipality ||= @client.get_triggers.select { |trigger| trigger_for_municipality?(trigger) }
  end

  # trigger names end with the agent's name, so "... Nižná Myšľa Jozef Mak" cannot be told from
  # a Nižná trigger by its name, its condition on the municipality can
  def trigger_for_municipality?(trigger)
    (agent.present? && trigger["name"] == trigger_name) ||
      municipality_condition_values(trigger["condition"]).include?(name)
  end

  # older triggers have a flat condition ({ "ticket.address_municipality" => { "value" => [...] } }),
  # newer ones the nested expert mode condition ({ "operator" => "OR", "conditions" => [...] })
  def municipality_condition_values(condition)
    return [] if !condition.is_a?(Hash)
    return condition["conditions"].flat_map { |nested| municipality_condition_values(nested) } if condition.key?("conditions")
    return Array(condition["value"]) if condition["name"] == "ticket.address_municipality"

    Array(condition.dig("ticket.address_municipality", "value"))
  end

  def agent_name
    [ agent.firstname, agent.lastname ].compact_blank.join(" ")
  end
end
