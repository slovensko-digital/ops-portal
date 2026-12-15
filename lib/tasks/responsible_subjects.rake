namespace :responsible_subjects do
  triage_admin_client = lambda do
    admin_token = ENV["TRIAGE_ZAMMAD_ADMIN_API_TOKEN"]
    abort "TRIAGE_ZAMMAD_ADMIN_API_TOKEN is missing, run without arguments for help" if admin_token.blank?

    ZammadApiClient.new(url: ENV.fetch("TRIAGE_ZAMMAD_URL"), http_token: admin_token)
  end

  validate = lambda do |change|
    change.validate!
  rescue change.class::Invalid => e
    abort "Nothing was changed:\n#{e.message.gsub(/^/, "  - ")}"
  end

  # true when the caller is to go on
  ask = lambda do |question|
    if ENV["DRY_RUN"].present?
      puts "Valid, nothing was changed (DRY_RUN)."
      next false
    end
    next true if question.nil? || ENV["YES"].present?

    abort "#{question} Confirm the changes above with YES=1" unless $stdin.tty?

    print "#{question} Make the changes above? [y/N] "
    abort "Nothing was changed." unless $stdin.gets.to_s.strip.casecmp?("y")
    true
  end

  # prints the plan, true when the caller is to go on
  confirm = lambda do |change, question|
    puts change.plan.map { "  #{_1}" }
    ask.call(question)
  end

  # prints the activation's checklist, ending with its problems, even when something stops it
  review = lambda do |activation, question|
    puts activation.plan, ""
    abort "Nothing was changed." if activation.problems.any?

    ask.call(question)
  end

  # asks to confirm that the municipality is the one to activate, and whether to go on when Triage needs fixing
  activation_question = lambda do |activation|
    questions = []
    if activation.municipality
      questions << "Check above that municipality #{activation.name} is the one to activate."
    end
    questions << "Some things are to be changed by hand in Triage after it, see above." if activation.triage_fixes.any?
    questions.join(" ").presence
  end

  # what to change by hand in Triage after the activation, with the ids of the records it created
  print_triage_fixes = lambda do |activation|
    fixes = activation.triage_fixes
    next if fixes.empty?

    puts "Change by hand in Triage:"
    puts fixes.map { "  - #{_1}#{"  ↗ #{_1.link}" if _1.link}" }
  end

  backoffice_arguments = lambda do
    {
      backoffice_url: ENV["BACKOFFICE_URL"],
      connector_webhook_url: ENV["CONNECTOR_WEBHOOK_URL"],
      backoffice_api_token: ENV["BACKOFFICE_API_TOKEN"].presence || SecureRandom.alphanumeric(43),
      backoffice_webhook_secret: ENV["BACKOFFICE_WEBHOOK_SECRET"].presence || SecureRandom.alphanumeric(43),
      receive_customer_activities: ENV["RECEIVE_CUSTOMER_ACTIVITIES"].present?
    }
  end

  print_backoffice_environment = lambda do |change, tenant|
    puts <<~ENVIRONMENT
      Done. The Backoffice's environment:
        OPS_RESPONSIBLE_SUBJECT=#{change.responsible_subject.subject_name}
        OPS_RESPONSIBLE_SUBJECT_ID=#{change.responsible_subject.id}
        WEBHOOK_TENANT_ID=#{tenant.id}
        API_TOKEN=#{tenant.backoffice_api_token}
        WEBHOOK_SECRET=#{tenant.backoffice_webhook_secret}
        OPS_CONNECTOR_URL=#{URI.join(change.connector_webhook_url, "/")}
    ENVIRONMENT
  end

  PRE_ACTIVATE_HELP = <<~HELP.freeze
    Prepares an archived municipality for importing its issues into Triage (triage:import_archived_issues), before
    activate_basic or activate_pro, the same for both. It activates nothing.

    Usage:
      bin/rails responsible_subjects:pre_activate \\
        MUNICIPALITY_ID=1234 \\
        TRIAGE_ZAMMAD_AGENT_EMAIL=jozef.mak@odkazprestarostu.sk \\
        DRY_RUN=1

    Arguments:
      MUNICIPALITY_ID, TRIAGE_ZAMMAD_AGENT_EMAIL, DRY_RUN and YES as in responsible_subjects:activate_basic. The agent
      owns all the municipality's tickets, the imported ones too: pass the same one to the activation.

    Environment:
      TRIAGE_ZAMMAD_ADMIN_API_TOKEN  required, see responsible_subjects:activate_basic

    Creates, or reuses and sets as it would create them:
      Portal  the municipality's responsible subject NAME of type Mesto, inactive
      Triage  the responsible subject's user, group NAME without an email address (nothing is sent from it until the
              activation sets it), accessible to the agent and the Portal Tech Account role, and the trigger
              "700 - Priradenie podnetu skupine NAME <agent>" assigning the municipality's tickets to the group, the
              agent and the responsible subject

    It prints the checklist of activate_basic and stops on the same problems, except the issues to import. Then:
      bin/rails triage:import_archived_issues MUNICIPALITY_ID=1234
      bin/rails responsible_subjects:activate_basic MUNICIPALITY_ID=1234 ...
  HELP

  desc "Prepare an archived municipality for importing its issues into Triage, run without arguments for help"
  task pre_activate: :environment do
    required = %w[MUNICIPALITY_ID TRIAGE_ZAMMAD_AGENT_EMAIL]
    if ENV["HELP"].present? || required.all? { ENV[_1].blank? }
      puts PRE_ACTIVATE_HELP
      next
    end

    pre_activation = ResponsibleSubjects::PreActivation.new(
      municipality_id: ENV["MUNICIPALITY_ID"],
      triage_agent_email: ENV["TRIAGE_ZAMMAD_AGENT_EMAIL"],
      client: triage_admin_client.call,
      log: ->(message) { puts message }
    )

    question = ("Check above that municipality #{pre_activation.name} is the one to prepare." if pre_activation.municipality)
    next unless review.call(pre_activation, question)

    pre_activation.call
    puts "Done. Import its issues: bin/rails triage:import_archived_issues MUNICIPALITY_ID=#{pre_activation.municipality.id}"
    print_triage_fixes.call(pre_activation)
  end

  ACTIVATE_BASIC_HELP = <<~HELP.freeze
    Activates a municipality as a BASIC (pro: false) responsible subject in the portal and in Triage. The municipality
    has to exist and not be active: archived on production, or created in /admin/municipalities/new, with its boundary
    mapped in /admin/municipality_boundaries. Without one the checklist warns (⚠ municipality), no issue can be
    reported in it until it is mapped, the task goes on. NAME below is its name. Its responsible subject of type Mesto
    is reused, or created.
    A municipality with city parts (Banská Bystrica, Trenčín) is activated as a whole: its responsible subject covers
    them all, the city parts are activated with it and the 700 trigger matches their tickets too.

    Usage:
      bin/rails responsible_subjects:activate_basic \\
        MUNICIPALITY_ID=1234 \\
        USERS=podatelna@nizna.sk,starosta@nizna.sk,jan.novak@nizna.sk \\
        TRIAGE_ZAMMAD_AGENT_EMAIL=jozef.mak@odkazprestarostu.sk \\
        DRY_RUN=1

    Arguments:
      MUNICIPALITY_ID         id of the municipality, see /admin/municipalities
      USERS                   emails of people who log in to the portal on behalf of the responsible subject,
                              comma separated without spaces (kamal rake doesn't pass quotes on), the first one is
                              the responsible subject's email and is notified about the municipality's tickets, the
                              others reply to issues
      TRIAGE_ZAMMAD_AGENT_EMAIL  email of the Triage Zammad agent (volunteer) who reviews, accepts and rejects
                                 incoming issues from the municipality
      DRY_RUN=1               only validate and list the changes, change nothing
      YES=1                   do not ask to confirm activating the municipality
      IMPORTED=1              activate it although some of its issues created since 2020-01-01 are not in Triage,
                              they stay only in the portal. Not needed when triage:import_archived_issues imported
                              them all

    Environment:
      TRIAGE_ZAMMAD_ADMIN_API_TOKEN  required, a Triage Zammad API token of an admin, with at least the
                                     permissions admin.group, admin.organization, admin.role, admin.trigger,
                                     admin.user and ticket.agent. The portal's TRIAGE_ZAMMAD_API_TOKEN cannot
                                     manage roles, organizations and triggers. Create it in Triage under
                                     Profile > Token Access. Deployed apps get it as a Kamal secret. Locally,
                                     .env.sample has the local Triage admin's token, or pass it for the run, e.g.
                                     TRIAGE_ZAMMAD_ADMIN_API_TOKEN=... bin/rails responsible_subjects:activate_basic ...

    First validates everything and stops without changing anything when:
      - the municipality does not exist (create it in /admin/municipalities/new), is active or has city parts with
        their own responsible subjects (Bratislava, Košice),
      - the municipality has several responsible subjects of type Mesto, or one that is active, has a Triage
        user or is named differently than NAME (Triage finds the organization by the responsible subject's name and
        the group and the trigger by the municipality's), another responsible subject, of any type, is named NAME.
        Its responsible subjects of other types (Iný subjekt) are listed and left as they are,
      - any of USERS exists in Triage, unless a member of the existing organization NAME, or is a responsible subject
        user in the portal, unless of the reused responsible subject,
      - the agent does not exist or is not an agent, an email address is invalid,
      - a Triage role the task assigns does not exist.

    It prints a checklist even when something stops it: the verdict first (✗ cannot be activated, ⚠ ready, then
    change things by hand in Triage, ✓ ready), then every record it touches in the portal and in Triage under a
    heading of its kind (municipality, city parts, responsible subject, issues not in Triage, group, agent,
    700 trigger, organization, users), whether it is new (+), reused (✓), left as it is (·), to check or change by hand (⚠) or
    stops the activation (✗), what the activation does with it, the attributes it changes (old → new, the values of
    a new record), those to change by hand in Triage (⚠ by hand) and a link to the record in the portal or Triage of
    the environment. It ends with the problems that stop the activation and what to change by hand in Triage after it.

    It shows the municipality and its responsible subject with their issues that are not in Triage by their original
    state (archived_state of an archived one), and asks to confirm activating them. Those created since 2020-01-01
    have to be imported into Triage first (pre_activate, then triage:import_archived_issues), this task doesn't import
    them and stops while any is not in Triage. Older ones stay only in the portal. Those in another state
    than Archivovaný are public and open to comments and changes once the municipality is active.

    A group, 700 trigger or organization NAME that an earlier activation left in Triage is reused (Triage can't
    delete groups and organizations) and set as the task would create it: the checklist shows what is there now and
    what it changes (e.g. an inactive trigger, a trigger of another responsible subject). The agent and the Portal
    Tech Account role get full access to the group. What it doesn't do is listed to change by hand in Triage, asked to
    confirm and listed again after the activation, a warning, not a problem: the municipality's other active 700
    triggers (e.g. of another volunteer), which still assign its tickets, to delete or deactivate, taking members of
    the organization who are not among USERS out of it. activate_pro takes the users out of an organization left
    there and deletes it, or deactivates it when Triage refuses to delete it.

    Then creates:
      Portal  responsible subject NAME of type Mesto of the municipality with the first of USERS as its email
              (inactive), or reuses the existing one
      Triage  the responsible subject's user with role Zodpovedný Subjekt (its external_id),
              group NAME for the agent, sending from podnety@triaz.odkazprestarostu.sk and accessible to the
              Portal Tech Account role, the agent gets full access to it,
              trigger "700 - Priradenie podnetu skupine NAME <agent>" assigning new portal tickets from NAME
              and its city parts (NAME::<city part>) to the group, the agent and the responsible subject,
              organization NAME with a user for the first of USERS with role Externý zodpovedný subjekt
              (Triage notifies the organization's users with this role) and for each of the other USERS
              with role Customer
              (meno.priezvisko@... is Meno Priezvisko, otherwise the first name is the part before @ and the
              last name is NAME)
      Portal  a responsible subject user for every one of USERS, then activates the municipality and its city
              parts (no longer archived), the responsible subject and the inactive subscriptions of its issues in
              another state than Archivovaný, their subscribers are notified again

    Triage changes cannot be rolled back. When a step fails, the steps printed before it are done and have to be
    finished or removed by hand.
  HELP

  desc "Activate a BASIC municipality in the portal and Triage, run without arguments for help"
  task activate_basic: :environment do
    required = %w[MUNICIPALITY_ID USERS TRIAGE_ZAMMAD_AGENT_EMAIL]
    if ENV["HELP"].present? || required.all? { ENV[_1].blank? }
      puts ACTIVATE_BASIC_HELP
      next
    end

    activation = ResponsibleSubjects::BasicActivation.new(
      municipality_id: ENV["MUNICIPALITY_ID"],
      user_emails: ENV["USERS"],
      triage_agent_email: ENV["TRIAGE_ZAMMAD_AGENT_EMAIL"],
      client: triage_admin_client.call,
      issues_imported: ENV["IMPORTED"].present?,
      log: ->(message) { puts message }
    )

    next unless review.call(activation, activation_question.call(activation))

    activation.call
    puts "Done."
    print_triage_fixes.call(activation)
  end


  BACKOFFICE_ARGUMENTS_HELP = <<~HELP.freeze
    BACKOFFICE_URL             URL of the Backoffice Zammad, the Connector calls its API
    CONNECTOR_WEBHOOK_URL      the portal's Connector webhook, the portal sends the Backoffice's issues to it,
                               defaults to the CONNECTOR_WEBHOOK_URL of the environment
    BACKOFFICE_API_TOKEN       the Backoffice's API_TOKEN, generated when empty
    BACKOFFICE_WEBHOOK_SECRET  the Backoffice's WEBHOOK_SECRET, generated when empty
    RECEIVE_CUSTOMER_ACTIVITIES=1  the Backoffice also gets the comments of citizens
  HELP

  ACTIVATE_PRO_HELP = <<~HELP.freeze
    Activates a municipality as a PRO (pro: true) responsible subject, with its own Backoffice, in the portal and in
    Triage. A BASIC responsible subject becomes PRO by responsible_subjects:upgrade_to_pro.

    Usage:
      bin/rails responsible_subjects:activate_pro \\
        MUNICIPALITY_ID=1234 \\
        TRIAGE_ZAMMAD_AGENT_EMAIL=jozef.mak@odkazprestarostu.sk \\
        BACKOFFICE_URL=https://nizna.odkazprestarostu.sk/ \\
        DRY_RUN=1

    Arguments:
      MUNICIPALITY_ID, TRIAGE_ZAMMAD_AGENT_EMAIL, DRY_RUN, YES and IMPORTED as in
      responsible_subjects:activate_basic
    #{BACKOFFICE_ARGUMENTS_HELP.gsub(/^/, "  ").rstrip}

    Environment:
      TRIAGE_ZAMMAD_ADMIN_API_TOKEN  required, see responsible_subjects:activate_basic

    First validates everything and stops without changing anything when:
      - anything responsible_subjects:activate_basic checks about the municipality, Triage and the agent is wrong,
        the municipality is confirmed as there,
      - a Connector::Tenant named NAME (the municipality's name) exists, a URL is not http(s).

    Then creates:
      Portal  responsible subject NAME, as responsible_subjects:activate_basic, without an email, or reuses the
              existing one
      Triage  the responsible subject's user, group NAME for the agent and the 700 trigger, as
              responsible_subjects:activate_basic. No organization and no users, the municipality works its tickets
              in the Backoffice
      Portal  the Client and Connector::Tenant of the Backoffice, then activates the municipality, the responsible
              subject with pro true and the subscriptions, as responsible_subjects:activate_basic

    Prints the environment of the Backoffice deployment at the end.

    Triage changes cannot be rolled back. When a step fails, the steps printed before it are done and have to be
    finished or removed by hand.
  HELP

  desc "Activate a PRO municipality with its own Backoffice, run without arguments for help"
  task activate_pro: :environment do
    required = %w[MUNICIPALITY_ID TRIAGE_ZAMMAD_AGENT_EMAIL BACKOFFICE_URL]
    if ENV["HELP"].present? || required.all? { ENV[_1].blank? }
      puts ACTIVATE_PRO_HELP
      next
    end

    activation = ResponsibleSubjects::ProActivation.new(
      municipality_id: ENV["MUNICIPALITY_ID"],
      triage_agent_email: ENV["TRIAGE_ZAMMAD_AGENT_EMAIL"],
      client: triage_admin_client.call,
      issues_imported: ENV["IMPORTED"].present?,
      log: ->(message) { puts message },
      **backoffice_arguments.call
    )

    next unless review.call(activation, activation_question.call(activation))

    print_backoffice_environment.call(activation, activation.call)
    print_triage_fixes.call(activation)
  end

  UPGRADE_TO_PRO_HELP = <<~HELP.freeze
    Upgrades the active BASIC responsible subject of a municipality to PRO, with its own Backoffice, in the portal and
    in Triage. NAME below is the municipality's name, its responsible subject of type Mesto has to be named NAME too.

    Usage:
      bin/rails responsible_subjects:upgrade_to_pro \\
        MUNICIPALITY_ID=1234 \\
        BACKOFFICE_URL=https://malacky.odkazprestarostu.sk/ \\
        DRY_RUN=1

    Arguments:
      MUNICIPALITY_ID            id of the municipality, see /admin/municipalities
    #{BACKOFFICE_ARGUMENTS_HELP.gsub(/^/, "  ").rstrip}
      DRY_RUN=1                  only validate and list the changes, change nothing
      YES=1                      do not ask to confirm the changes

    Environment:
      TRIAGE_ZAMMAD_ADMIN_API_TOKEN  required, see responsible_subjects:activate_basic

    First validates everything and stops without changing anything when:
      - the municipality does not exist, has no or several responsible subjects of type Mesto, the responsible
        subject is not named NAME, is not active, is PRO already, or has an active Client,
      - a Connector::Tenant named NAME exists, other than the one a downgrade disabled,
      - its Triage user, group NAME or 700 trigger is missing, a URL is not http(s).

    Then lists the changes and asks to confirm them:
      Triage  keeps the responsible subject user, group NAME and the 700 trigger,
              takes the users of organization NAME out of it, role Externý zodpovedný subjekt becomes Customer,
              so Triage stops emailing them about the tickets, then deletes the organization. The users stay in
              Triage and in the portal, where they become citizens. What should happen to them is not decided yet
      Portal  the Client and Connector::Tenant of the Backoffice, or enables those a downgrade disabled, keeping the
              Tenant's id, then sets the responsible subject pro true

    Prints the environment of the Backoffice deployment at the end.

    Triage changes cannot be rolled back. When a step fails, the steps printed before it are done and have to be
    finished or removed by hand.
  HELP

  desc "Upgrade a BASIC responsible subject to PRO with its own Backoffice, run without arguments for help"
  task upgrade_to_pro: :environment do
    if ENV["HELP"].present? || %w[MUNICIPALITY_ID BACKOFFICE_URL].all? { ENV[_1].blank? }
      puts UPGRADE_TO_PRO_HELP
      next
    end

    upgrade = ResponsibleSubjects::ProUpgrade.new(
      municipality_id: ENV["MUNICIPALITY_ID"],
      client: triage_admin_client.call,
      log: ->(message) { puts message },
      **backoffice_arguments.call
    )

    validate.call(upgrade)
    next unless confirm.call(upgrade, "#{upgrade.name} is BASIC.")

    print_backoffice_environment.call(upgrade, upgrade.call)
  end

  DOWNGRADE_TO_BASIC_HELP = <<~HELP.freeze
    Downgrades the PRO responsible subject of a municipality to BASIC: it stops working its tickets in its Backoffice
    and gets Triage's emails again. Its tickets are all in Triage already. NAME below is the municipality's name, its
    responsible subject of type Mesto has to be named NAME too.

    Usage:
      bin/rails responsible_subjects:downgrade_to_basic \\
        MUNICIPALITY_ID=1234 \\
        USERS=podatelna@malacky.sk,jan.novak@malacky.sk \\
        DRY_RUN=1

    Arguments:
      MUNICIPALITY_ID  id of the municipality, see /admin/municipalities
      USERS            as in responsible_subjects:activate_basic, the first one becomes the responsible subject's
                       email. A user who is in Triage already (e.g. a customer since the upgrade) joins the organization
      DRY_RUN=1        only validate and list the changes, change nothing
      YES=1            do not ask to confirm the changes

    Environment:
      TRIAGE_ZAMMAD_ADMIN_API_TOKEN  required, see responsible_subjects:activate_basic

    First validates everything and stops without changing anything when:
      - the municipality does not exist, has no or several responsible subjects of type Mesto, the responsible
        subject is not named NAME, is not active, is not PRO, or has no active Client,
      - its group NAME or 700 trigger is missing in Triage, organization NAME exists,
      - any of USERS is in a Triage organization, or a user of another responsible subject in the portal,
      - an email address is invalid, a Triage role the task assigns does not exist.

    Then lists the changes and asks to confirm them:
      Triage  keeps the responsible subject user, group NAME and the 700 trigger,
              creates organization NAME with its users, as responsible_subjects:activate_basic
      Portal  a responsible subject user for every one of USERS, disables the Client and Connector::Tenant of the
              Backoffice (upgrade_to_pro enables them again), then sets the responsible subject pro false

    Triage changes cannot be rolled back. When a step fails, the steps printed before it are done and have to be
    finished or removed by hand.
  HELP

  desc "Downgrade a PRO responsible subject to BASIC, run without arguments for help"
  task downgrade_to_basic: :environment do
    if ENV["HELP"].present? || %w[MUNICIPALITY_ID USERS].all? { ENV[_1].blank? }
      puts DOWNGRADE_TO_BASIC_HELP
      next
    end

    downgrade = ResponsibleSubjects::ProDowngrade.new(
      municipality_id: ENV["MUNICIPALITY_ID"],
      user_emails: ENV["USERS"],
      client: triage_admin_client.call,
      log: ->(message) { puts message }
    )

    validate.call(downgrade)
    next unless confirm.call(downgrade, "#{downgrade.name} is PRO.")

    downgrade.call
    puts "Done. Stop its Backoffice, the portal no longer accepts it."
  end
end
