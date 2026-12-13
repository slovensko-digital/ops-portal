namespace :triage do
  municipality = lambda do |variable|
    id = ENV[variable].presence or abort "#{variable} is missing"
    Municipality.find_by(id: id) or abort "No municipality #{id}"
  end

  setup_client = lambda do
    token = ENV["TRIAGE_ZAMMAD_ADMIN_API_TOKEN"].presence
    token && ZammadApiClient.new(url: ENV.fetch("TRIAGE_ZAMMAD_URL"), http_token: token)
  end

  desc <<~DESC
    Imports the issues of an archived municipality into Triage, Triage keeps running as usual (Triage::ArchivedIssuesImport):
      bin/rails triage:import_archived_issues MUNICIPALITY_ID=7 [DRY_RUN=1] [TRIAGE_ZAMMAD_ADMIN_API_TOKEN=...]
    The admin token creates the municipality's Triage group when there is none. Then activate it with IMPORTED=1.
  DESC
  task import_archived_issues: :environment do
    import = Triage::ArchivedIssuesImport.new(municipality: municipality.("MUNICIPALITY_ID"), setup_client: setup_client.())
    begin
      import.validate!
    rescue Triage::ArchivedIssuesImport::Invalid => e
      abort e.message
    end

    puts "#{import.issues.count} issues of #{import.municipality.name} to import, Triage group #{import.group&.name || "to create"}"
    next puts("Nothing was changed (DRY_RUN).") if ENV["DRY_RUN"].present?

    import.run!
    puts "Their SyncIssueToTriageJob jobs are enqueued, see /admin/good_job."
  end

  desc <<~DESC
    Local development and PR previews: imports an archived municipality while citizens report issues in an active one,
    then checks both (Triage::ImportSimulation):
      bin/rails triage:simulate_import MUNICIPALITY_ID=7 TRAFFIC_MUNICIPALITY_ID=12 [TRAFFIC=5] [TRIAGE_ZAMMAD_ADMIN_API_TOKEN=...]
  DESC
  task simulate_import: :environment do
    passed = Triage::ImportSimulation.new(
      municipality: municipality.("MUNICIPALITY_ID"),
      traffic_municipality: municipality.("TRAFFIC_MUNICIPALITY_ID"),
      traffic: ENV.fetch("TRAFFIC", 5).to_i,
      setup_client: setup_client.()
    ).run
    exit 1 unless passed
  end
end
