# The Triage setup of a municipality shared by BasicActivation, ProActivation, ProUpgrade and ProDowngrade: the responsible subject user, the
# group of the agent (volunteer) who reviews the municipality's tickets, and the 700 trigger assigning new portal
# tickets from the municipality, and tickets moved to the responsible subject later, to the group, the agent and the
# responsible subject. So the same agent always handles the responsible subject's tickets.
#
# Expects name, triage_agent_email and @client (ZammadApiClient with an admin token).
module ResponsibleSubjects::TriageSetup
  include ResponsibleSubjects::Checklist

  GROUP_EMAIL_ADDRESS = "podnety@triaz.odkazprestarostu.sk"
  PORTAL_TECH_ACCOUNT_ROLE = "Portal Tech Account"
  AGENT_ROLE = "Agent"
  TRIGGER_NAME_PREFIX = "700 - Priradenie podnetu skupine"

  def agent
    @agent ||= @client.find_user_by_email(triage_agent_email) if triage_agent_email.present?
  end

  def trigger_name
    "#{TRIGGER_NAME_PREFIX} #{name} #{agent_name}"
  end

  private

  # the responsible subject user, the group, the agent and the 700 trigger, existing or new, see
  # ResponsibleSubjects::Checklist
  def triage_checklist(responsible_subject)
    [
      "Triage",
      if responsible_subject&.external_id.present?
        checklist_line("responsible subject user", "exists", "Triage user #{responsible_subject.external_id}", PROBLEM)
      else
        checklist_line("responsible subject user", "new", "#{name}, role Zodpovedný Subjekt", "create")
      end,
      if triage_group
        checklist_line("group", "exists", "#{name} (#{triage_group.id})", "✗ already exists")
      else
        checklist_line("group", "new", "#{name}, email #{GROUP_EMAIL_ADDRESS}, role #{PORTAL_TECH_ACCOUNT_ROLE}", "create")
      end,
      agent_checklist,
      *trigger_checklist
    ]
  end

  def agent_checklist
    return checklist_line("agent", "missing", triage_agent_email.presence || "TRIAGE_ZAMMAD_AGENT_EMAIL not given", PROBLEM) if agent.nil?

    action = agent_errors.any? ? PROBLEM : "gets group #{name}"
    checklist_line("agent", "exists", "#{agent_name} (#{agent.id}), #{triage_agent_email}", action)
  end

  def trigger_checklist
    return [ checklist_line("700 trigger", "new", agent ? trigger_name : "#{TRIGGER_NAME_PREFIX} #{name}", "create") ] if triggers_for_municipality.empty?

    triggers_for_municipality.map do |trigger|
      checklist_line("700 trigger", "exists", "#{trigger["name"]} (#{trigger["id"]}#{", inactive" unless trigger["active"]})", "✗ already exists")
    end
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

  # for a municipality with no Triage setup yet
  def new_triage_setup_errors
    errors = []
    errors << "Triage email address #{GROUP_EMAIL_ADDRESS} does not exist" unless @client.find_email_address(GROUP_EMAIL_ADDRESS)
    errors << "Triage role #{PORTAL_TECH_ACCOUNT_ROLE} does not exist" unless @client.find_role_by_name(PORTAL_TECH_ACCOUNT_ROLE)
    return errors if name.blank?

    errors << "Triage group #{name} already exists" if triage_group
    triggers_for_municipality.each do |trigger|
      errors << "Triage trigger #{trigger["name"].inspect} (#{trigger["id"]}) already exists"
    end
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
    responsible_subject.update!(external_id: @client.create_responsible_subject!(responsible_subject))
    @log.call("Triage: responsible subject user #{responsible_subject.external_id}")
  end

  def create_group!
    group_id = @client.create_group!(name, email_address_id: @client.find_email_address(GROUP_EMAIL_ADDRESS)["id"])
    @client.add_group_to_role!(PORTAL_TECH_ACCOUNT_ROLE, group_id)
    @log.call("Triage: group #{group_id}, accessible to role #{PORTAL_TECH_ACCOUNT_ROLE}")

    @client.add_user_to_group(agent.id, name)
    @log.call("Triage: agent #{agent_name} added to the group")

    group_id
  end

  def create_trigger!(group_id, responsible_subject)
    @client.create_trigger!(trigger_attributes(group_id, responsible_subject))
    @log.call("Triage: trigger #{trigger_name}")
  end

  def trigger_attributes(group_id, responsible_subject)
    {
      name: trigger_name,
      # Zammad expert mode: a new ticket from the municipality, or a ticket whose responsible subject was changed to it
      condition: {
        "operator" => "OR",
        "conditions" => [
          {
            "operator" => "AND",
            "conditions" => [
              # Zammad matches the action only as a string, the trigger never fires with [ "create" ]
              { "name" => "ticket.action", "operator" => "is", "value" => "create" },
              { "name" => "ticket.process_type", "operator" => "is", "value" => [ "portal_issue_verification", "portal_issue_triage" ] },
              { "name" => "ticket.address_municipality", "operator" => "is", "value" => [ name ] }
            ]
          },
          {
            "operator" => "AND",
            "conditions" => [
              { "name" => "ticket.responsible_subject", "operator" => "has changed", "value" => [] },
              { "name" => "ticket.responsible_subject", "operator" => "is", "value" => [ { "label" => name, "value" => responsible_subject.id } ] }
            ]
          }
        ]
      },
      perform: {
        "ticket.group_id" => { "value" => group_id },
        "ticket.owner_id" => { "pre_condition" => "specific", "value" => agent.id },
        "ticket.responsible_subject" => { "value" => { "value" => responsible_subject.id, "label" => name } }
      },
      disable_notification: true,
      note: "#{TRIGGER_NAME_PREFIX} #{name}",
      activator: "action",
      execution_condition_mode: "selective",
      active: true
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
