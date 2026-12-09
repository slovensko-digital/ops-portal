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

  # prints the activation's checklist, existing and new records, even when something stops it, then its problems
  review = lambda do |activation, question|
    puts activation.plan
    problems = activation.problems
    abort "\nNothing was changed, the problems:\n#{problems.join("\n").gsub(/^/, "  - ")}" if problems.any?

    ask.call(question)
  end

  # asks to confirm only when a municipality named NAME exists, reused or in another district
  existing_municipality_question = lambda do |activation|
    if activation.existing_municipality
      "Municipality #{activation.name} exists, check above that it is the one to activate."
    elsif activation.municipalities_in_other_districts.any?
      "Municipality #{activation.name} exists in another district, check above that a new one is to be created in #{activation.district.name}."
    end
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

  ACTIVATE_BASIC_HELP = <<~HELP.freeze
    Activates a municipality as a BASIC (pro: false) responsible subject in the portal and in Triage. An existing
    municipality that is not active (archived on production) is reused, with its responsible subject of type Mesto.

    Usage:
      bin/rails responsible_subjects:activate_basic \\
        BOUNDARY_ID=1273 \\
        NAME="Nižná" \\
        DISTRICT="Žilinský kraj" \\
        USERS="podatelna@nizna.sk, starosta@nizna.sk, jan.novak@nizna.sk" \\
        TRIAGE_ZAMMAD_AGENT_EMAIL=jozef.mak@odkazprestarostu.sk \\
        DRY_RUN=1

    Arguments:
      BOUNDARY_ID             id of the municipality boundary (not a district), see /admin/municipality_boundaries,
                              defaults to the existing municipality's own
      NAME                    name of the municipality and its responsible subject, e.g. Nižná
      DISTRICT                name of the district (kraj) of the municipality, e.g. Žilinský kraj, required, the
                              existing municipality is looked up by NAME in it, case-insensitive
      USERS                   emails of people who log in to the portal on behalf of the responsible subject,
                              comma separated, the first one is the responsible subject's email and is notified
                              about the municipality's tickets, the others reply to issues
      TRIAGE_ZAMMAD_AGENT_EMAIL  email of the Triage Zammad agent (volunteer) who reviews, accepts and rejects
                                 incoming issues from the municipality
      DRY_RUN=1               only validate and list the changes, change nothing
      YES=1                   do not ask to confirm reusing an existing municipality
      IMPORTED=1              the existing municipality's issues created since 2020-01-01 that are not in Triage are
                              imported into Triage (import_mode), required when it has any

    Environment:
      TRIAGE_ZAMMAD_ADMIN_API_TOKEN  required, a Triage Zammad API token of an admin, with at least the
                                     permissions admin.group, admin.organization, admin.role, admin.trigger,
                                     admin.user and ticket.agent. The portal's TRIAGE_ZAMMAD_API_TOKEN cannot
                                     manage roles, organizations and triggers. Create it in Triage under
                                     Profile > Token Access. Deployed apps get it as a Kamal secret. Locally,
                                     .env.sample has the local Triage admin's token, or pass it for the run, e.g.
                                     TRIAGE_ZAMMAD_ADMIN_API_TOKEN=... bin/rails responsible_subjects:activate_basic ...

    First validates everything and stops without changing anything when:
      - the boundary does not exist, is a district or already belongs to another municipality,
      - several municipalities named NAME are in DISTRICT, the municipality is active or has city parts,
      - the existing municipality has several responsible subjects of type Mesto, or one that is active, has a Triage
        user or is named differently than NAME (Triage finds the organization by the responsible subject's name and
        the group and the trigger by the municipality's), another responsible subject, of any type, is named NAME.
        Its responsible subjects of other types (Iný subjekt) are listed and left as they are,
      - a group, organization or 700 trigger for NAME exists in Triage,
      - any of USERS exists in Triage, or is a responsible subject user in the portal,
      - the district does not exist,
      - the agent does not exist or is not an agent, an email address is invalid,
      - a Triage role the task assigns does not exist.

    It prints a checklist of every record it touches in the portal and in Triage before the problems, even when
    something stops it: whether the record exists or is new, and what happens to it (reuse, create, link, keep,
    left as it is), ✗ when it stops the activation. The boundary line names the municipality the boundary is linked
    to and any other municipality whose location lies in it. When the municipality exists, it shows the municipality
    and its responsible subject with their issues that are not in Triage by their original state (archived_state of
    an archived one), and asks to confirm reusing them. Those created since 2020-01-01 have to be imported into
    Triage (import_mode) first, this task doesn't and stops until IMPORTED=1 says they are: restrict public access to
    Triage and the Backoffices first. Older ones
    stay only in the portal. Those in another state than Archivovaný are public and open to comments and changes
    once the municipality is active. When a municipality named NAME exists only in another district, it
    shows it and asks to confirm creating a new one in DISTRICT.

    Then creates:
      Portal  municipality NAME in DISTRICT at the boundary (inactive), responsible subject NAME of type Mesto with the
              first of USERS as its email (inactive), or reuses the existing ones
      Triage  the responsible subject's user with role Zodpovedný Subjekt (its external_id),
              group NAME for the agent, sending from podnety@triaz.odkazprestarostu.sk and accessible to the
              Portal Tech Account role, the agent gets full access to it,
              trigger "700 - Priradenie podnetu skupine NAME <agent>" assigning new portal tickets from NAME
              to the group, the agent and the responsible subject,
              organization NAME with a user for the first of USERS with role Externý zodpovedný subjekt
              (Triage notifies the organization's users with this role) and for each of the other USERS
              with role Customer
              (meno.priezvisko@... is Meno Priezvisko, otherwise the first name is the part before @ and the
              last name is NAME)
      Portal  a responsible subject user for every one of USERS, then activates the municipality (no longer
              archived) and the responsible subject

    Triage changes cannot be rolled back. When a step fails, the steps printed before it are done and have to be
    finished or removed by hand.
  HELP

  desc "Activate a BASIC municipality in the portal and Triage, run without arguments for help"
  task activate_basic: :environment do
    required = %w[BOUNDARY_ID NAME DISTRICT USERS TRIAGE_ZAMMAD_AGENT_EMAIL]
    if ENV["HELP"].present? || required.all? { ENV[_1].blank? }
      puts ACTIVATE_BASIC_HELP
      next
    end

    activation = ResponsibleSubjects::BasicActivation.new(
      boundary_id: ENV["BOUNDARY_ID"],
      name: ENV["NAME"],
      district_name: ENV["DISTRICT"],
      user_emails: ENV["USERS"],
      triage_agent_email: ENV["TRIAGE_ZAMMAD_AGENT_EMAIL"],
      client: triage_admin_client.call,
      issues_imported: ENV["IMPORTED"].present?,
      log: ->(message) { puts message }
    )

    next unless review.call(activation, existing_municipality_question.call(activation))

    activation.call
    puts "Done."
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
        BOUNDARY_ID=1273 \\
        NAME="Nižná" \\
        DISTRICT="Žilinský kraj" \\
        TRIAGE_ZAMMAD_AGENT_EMAIL=jozef.mak@odkazprestarostu.sk \\
        BACKOFFICE_URL=https://nizna.odkazprestarostu.sk/ \\
        DRY_RUN=1

    Arguments:
      BOUNDARY_ID, NAME, DISTRICT, TRIAGE_ZAMMAD_AGENT_EMAIL, DRY_RUN, YES and IMPORTED as in
      responsible_subjects:activate_basic
    #{BACKOFFICE_ARGUMENTS_HELP.gsub(/^/, "  ").rstrip}

    Environment:
      TRIAGE_ZAMMAD_ADMIN_API_TOKEN  required, see responsible_subjects:activate_basic

    First validates everything and stops without changing anything when:
      - anything responsible_subjects:activate_basic checks about the municipality, Triage and the agent is wrong,
        an existing municipality is reused and confirmed as there,
      - a Connector::Tenant named NAME exists, a URL is not http(s).

    Then creates:
      Portal  municipality NAME and responsible subject NAME, as responsible_subjects:activate_basic, without an email,
              or reuses the existing ones
      Triage  the responsible subject's user, group NAME for the agent and the 700 trigger, as
              responsible_subjects:activate_basic. No organization and no users, the municipality works its tickets
              in the Backoffice
      Portal  the Client and Connector::Tenant of the Backoffice, then activates the municipality and the responsible
              subject with pro true

    Prints the environment of the Backoffice deployment at the end.

    Triage changes cannot be rolled back. When a step fails, the steps printed before it are done and have to be
    finished or removed by hand.
  HELP

  desc "Activate a PRO municipality with its own Backoffice, run without arguments for help"
  task activate_pro: :environment do
    required = %w[BOUNDARY_ID NAME DISTRICT TRIAGE_ZAMMAD_AGENT_EMAIL BACKOFFICE_URL]
    if ENV["HELP"].present? || required.all? { ENV[_1].blank? }
      puts ACTIVATE_PRO_HELP
      next
    end

    activation = ResponsibleSubjects::ProActivation.new(
      boundary_id: ENV["BOUNDARY_ID"],
      name: ENV["NAME"],
      district_name: ENV["DISTRICT"],
      triage_agent_email: ENV["TRIAGE_ZAMMAD_AGENT_EMAIL"],
      client: triage_admin_client.call,
      issues_imported: ENV["IMPORTED"].present?,
      log: ->(message) { puts message },
      **backoffice_arguments.call
    )

    next unless review.call(activation, existing_municipality_question.call(activation))

    print_backoffice_environment.call(activation, activation.call)
  end

  UPGRADE_TO_PRO_HELP = <<~HELP.freeze
    Upgrades an active BASIC responsible subject to PRO, with its own Backoffice, in the portal and in Triage.

    Usage:
      bin/rails responsible_subjects:upgrade_to_pro \\
        NAME="Malacky" \\
        BACKOFFICE_URL=https://malacky.odkazprestarostu.sk/ \\
        DRY_RUN=1

    Arguments:
      NAME                       subject name of the responsible subject, e.g. Malacky
    #{BACKOFFICE_ARGUMENTS_HELP.gsub(/^/, "  ").rstrip}
      DRY_RUN=1                  only validate and list the changes, change nothing
      YES=1                      do not ask to confirm the changes

    Environment:
      TRIAGE_ZAMMAD_ADMIN_API_TOKEN  required, see responsible_subjects:activate_basic

    First validates everything and stops without changing anything when:
      - the responsible subject does not exist, is not active, is PRO already, or has an active Client,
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
    if ENV["HELP"].present? || %w[NAME BACKOFFICE_URL].all? { ENV[_1].blank? }
      puts UPGRADE_TO_PRO_HELP
      next
    end

    upgrade = ResponsibleSubjects::ProUpgrade.new(
      name: ENV["NAME"],
      client: triage_admin_client.call,
      log: ->(message) { puts message },
      **backoffice_arguments.call
    )

    validate.call(upgrade)
    next unless confirm.call(upgrade, "#{upgrade.name} is BASIC.")

    print_backoffice_environment.call(upgrade, upgrade.call)
  end

  DOWNGRADE_TO_BASIC_HELP = <<~HELP.freeze
    Downgrades a PRO responsible subject to BASIC: it stops working its tickets in its Backoffice and gets Triage's
    emails again. Its tickets are all in Triage already.

    Usage:
      bin/rails responsible_subjects:downgrade_to_basic \\
        NAME="Malacky" \\
        USERS="podatelna@malacky.sk, jan.novak@malacky.sk" \\
        DRY_RUN=1

    Arguments:
      NAME       subject name of the responsible subject, e.g. Malacky
      USERS      as in responsible_subjects:activate_basic, the first one becomes the responsible subject's email.
                 A user who is in Triage already (e.g. a customer since the upgrade) joins the organization
      DRY_RUN=1  only validate and list the changes, change nothing
      YES=1      do not ask to confirm the changes

    Environment:
      TRIAGE_ZAMMAD_ADMIN_API_TOKEN  required, see responsible_subjects:activate_basic

    First validates everything and stops without changing anything when:
      - the responsible subject does not exist, is not active, is not PRO, or has no active Client,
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
    if ENV["HELP"].present? || %w[NAME USERS].all? { ENV[_1].blank? }
      puts DOWNGRADE_TO_BASIC_HELP
      next
    end

    downgrade = ResponsibleSubjects::ProDowngrade.new(
      name: ENV["NAME"],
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
