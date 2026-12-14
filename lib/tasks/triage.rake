namespace :triage do
  municipality = lambda do |variable|
    id = ENV[variable].presence or abort "#{variable} is missing"
    Municipality.find_by(id: id) or abort "No municipality #{id}"
  end

  admin_client = lambda do
    abort "TRIAGE_ZAMMAD_ADMIN_API_TOKEN is missing, an admin's Triage token, see responsible_subjects:activate_basic" if ENV["TRIAGE_ZAMMAD_ADMIN_API_TOKEN"].blank?

    TriageZammadEnvironment.admin_client
  end

  desc <<~DESC
    Imports the issues of an archived municipality into Triage, Triage keeps running as usual (Triage::ArchivedIssuesImport):
      TRIAGE_ZAMMAD_ADMIN_API_TOKEN=... bin/rails triage:import_archived_issues MUNICIPALITY_ID=7 [LIMIT=20] [DRY_RUN=1]
    After responsible_subjects:pre_activate, the agent of its 700 trigger owns the tickets. Oldest first. LIMIT imports
    only that many, the oldest of each original state in turn, to try it first; a run without it imports the rest. Then
    activate it with IMPORTED=1.
  DESC
  task import_archived_issues: :environment do
    import = Triage::ArchivedIssuesImport.new(municipality: municipality.("MUNICIPALITY_ID"), client: admin_client.())
    begin
      import.validate!
    rescue Triage::ArchivedIssuesImport::Invalid => e
      abort e.message
    end

    limit = (Integer(ENV["LIMIT"]) rescue abort("LIMIT is not a number")) if ENV["LIMIT"].present?
    selected = import.issues_to_import(limit:)
    puts "#{selected.size} of #{import.issues.count} issues of #{import.municipality.name} to import into Triage group " \
      "#{import.group.name} (#{import.group.id}), owned by Triage user #{import.owner_id}"
    puts "  #{selected.map(&:id).join(", ")}" if limit
    next puts("Nothing was changed (DRY_RUN).") if ENV["DRY_RUN"].present?

    import.run!(limit:)
    puts "Their SyncIssueToTriageJob jobs are enqueued, see /admin/good_job."
  end

  desc <<~DESC
    Local development and PR previews: imports an archived municipality while citizens report issues in an active one,
    then checks both (Triage::ImportSimulation):
      TRIAGE_ZAMMAD_ADMIN_API_TOKEN=... bin/rails triage:simulate_import MUNICIPALITY_ID=7 TRAFFIC_MUNICIPALITY_ID=12 [TRAFFIC=5]
    It pre-activates the archived one with TRIAGE_ZAMMAD_AGENT_EMAIL (dobrovolnik@example.org).
  DESC
  task simulate_import: :environment do
    passed = Triage::ImportSimulation.new(
      municipality: municipality.("MUNICIPALITY_ID"),
      traffic_municipality: municipality.("TRAFFIC_MUNICIPALITY_ID"),
      traffic: ENV.fetch("TRAFFIC", 5).to_i,
      admin_client: admin_client.()
    ).run
    exit 1 unless passed
  end
end
