# Imports an archived municipality's issues into Triage (Triage::ArchivedIssuesImport) while citizens report and
# comment issues in an active one, then checks that the import ran in import mode and the rest of Triage did not:
#
#   imported  the issue is out of the archive and still hidden on the portal, its ticket and comments keep their
#             created_at, no trigger ran for it (no webhook back to the portal, no article of a trigger), no subscriber
#             of it got a notification
#   traffic   the ticket of a new issue is routed by its 700 trigger, its comment reaches Triage, as usual
#
# Local development and PR previews only, it creates issues and comments:
#
#   bin/rails triage:simulate_import MUNICIPALITY_ID=<archived> TRAFFIC_MUNICIPALITY_ID=<active BASIC> [TRAFFIC=5]
#
# or in a console (bin/preview console pNNN portal): Triage::ImportSimulation.new(...).run
class Triage::ImportSimulation
  COMMENT = "Simulácia importu: komentár, ktorý bol napísaný ešte pred archiváciou."
  WAIT = 5.minutes

  def initialize(municipality:, traffic_municipality:, traffic: 5, setup_client: nil, out: $stdout)
    raise "Only for local development and PR previews" unless Rails.env.local? || Preview.enabled?

    @municipality = municipality
    @traffic_municipality = traffic_municipality
    @traffic = traffic
    @import = Triage::ArchivedIssuesImport.new(municipality: municipality, setup_client: setup_client)
    @client = TriageZammadEnvironment.client
    @out = out
    @results = []
  end

  # true when every check passed
  def run
    @import.validate!
    template = @traffic_municipality.issues.where.not(state: Issues::State.archived).joins(:photos_attachments).first
    raise "#{@traffic_municipality.name} has no issue with a photo to copy" unless template

    imported = prepare_imported_issues
    @started_at = Time.current

    say "Importing #{imported.size} issues of #{@municipality.name}, #{@traffic} new issues in #{@traffic_municipality.name} meanwhile"
    @import.run!
    traffic = Array.new(@traffic) do |n|
      report_issue(template, n).tap { sleep 1 }
    end

    wait_until("the import and the new issues reach Triage") do
      imported.all? { |issue| issue.reload.resolution_external_id || issue.triage_external_id } &&
        traffic.all? { |issue| issue.reload.triage_external_id }
    end
    traffic_comments = traffic.select(&:triage_external_id).map { |issue| comment_on(issue) }
    wait_until("the new comments reach Triage") { traffic_comments.all? { |comment| comment.reload.triage_external_id } }
    sleep 10 # webhooks of Triage and their portal jobs

    imported.each { |issue| check_imported(issue) }
    traffic.each { |issue| check_traffic(issue) }
    report
  end

  private

  # a subscription of its author and a comment of the past, to see that neither shows up now
  def prepare_imported_issues
    @import.issues.to_a.each do |issue|
      issue.author&.subscribe_to(issue) unless issue.subscriptions.exists?(subscriber: issue.author)
      next if issue.comments.exists?

      commented_at = issue.created_at + 2.days
      comment = Issues::UserComment.new(text: COMMENT, user_author: issue.author, created_at: commented_at, updated_at: commented_at)
      comment.build_activity(issue: issue, type: Issues::CommentActivity, created_at: commented_at, updated_at: commented_at)
      comment.save!
    end
  end

  # as Issues::Draft#publish! does
  def report_issue(template, n)
    issue = Issue.new(
      template.attributes.slice(*%w[category_id subcategory_id subtype_id latitude longitude municipality_id
        municipality_district_id responsible_subject_id], *template.attributes.keys.grep(/\Aaddress_/)).merge(
        issue_type: :issue,
        title: "Simulácia importu: nový podnet #{n + 1}",
        description: "Nový podnet nahlásený počas importu archivovanej obce #{@municipality.name}.",
        author: template.author,
        state: Issues::State.find_by!(key: "waiting")
      )
    )
    issue.photos.attach(template.photos.first.blob)
    issue.save!
    issue.author.subscribe_to(issue)
    SyncIssueToTriageJob.perform_later(issue)
    issue
  end

  def comment_on(issue)
    comment = Issues::UserPrivateComment.new(text: "Simulácia importu: doplnenie k podnetu.", user_author: issue.author)
    comment.build_activity(issue: issue, type: Issues::CommentActivity)
    comment.save!
    SyncIssueActivityObjectToTriageJob.perform_later(issue: issue, activity_object: comment)
    comment
  end

  def check_imported(issue)
    label = "imported #{issue_label(issue)}"
    ticket_id = issue.resolution_external_id || issue.triage_external_id
    ticket = @client.raw_api_request(:get, "tickets/#{ticket_id}")
    articles = @client.raw_api_request(:get, "ticket_articles/by_ticket/#{ticket_id}")

    check label, "out of the archive, #{issue.state.name} (was #{issue.archived_state&.name})", issue.state.key != "archived"
    check label, "hidden on the portal", Issue.searchable.where(id: issue.id).none?
    check label, "ticket created_at #{time(ticket["created_at"])} = the issue's", same_time?(ticket["created_at"], issue.created_at)
    issue.comments.each do |comment|
      article = articles.find { |a| a["id"] == comment.triage_external_id }
      check label, "comment created_at #{time(article&.dig("created_at"))} = the comment's",
        article && same_time?(article["created_at"], comment.created_at)
    end
    check label, "no trigger article (#{articles.size} articles, #{issue.comments.size + 1} sent)",
      articles.size == issue.comments.size + 1
    check label, "no webhook of Triage back to the portal", portal_jobs_of_ticket(ticket_id).none?
    check label, "no notification of its subscribers", notifications_of(issue).none?
  end

  def check_traffic(issue)
    label = "traffic #{issue_label(issue)}"
    check label, "reached Triage", issue.triage_external_id
    return unless issue.triage_external_id

    ticket = @client.raw_api_request(:get, "tickets/#{issue.triage_external_id}")
    group = @client.get_groups.find { |g| g.id == ticket["group_id"] }&.name

    check label, "ticket created now", Time.zone.parse(ticket["created_at"]) >= @started_at - 1.minute
    check label, "routed by its 700 trigger, group #{group}", group != ZammadApiClient::DEFAULT_GROUP
    check label, "its comment reached Triage", issue.comments.any? && issue.comments.all?(&:triage_external_id)
  end

  def portal_jobs_of_ticket(ticket_id)
    GoodJob::Job.where("job_class LIKE 'Triage::%'").where(created_at: @started_at..)
      .select { |job| job.serialized_params.dig("arguments", 0) == ticket_id }
  end

  def notifications_of(issue)
    gids = [ issue.to_global_id.to_s, *issue.subscriptions.map { |s| s.to_global_id.to_s } ]
    GoodJob::Job.where("job_class LIKE 'Notifications::%' OR job_class = 'ActionMailer::MailDeliveryJob'")
      .where(created_at: @started_at..)
      .select { |job| gids.any? { |gid| job.serialized_params.to_json.include?(gid) } }
  end

  def wait_until(what)
    say "Waiting until #{what}..."
    deadline = WAIT.from_now
    sleep 2 until yield || Time.current > deadline
    say "  timed out after #{WAIT.inspect}" unless yield
  end

  def check(label, text, ok)
    ok = !!ok
    @results << ok
    say "  #{ok ? "✓" : "✗"} #{label}: #{text}"
  end

  def report
    failed = @results.count(false)
    say failed.zero? ? "\n✓ all #{@results.size} checks passed" : "\n✗ #{failed} of #{@results.size} checks failed"
    failed.zero?
  end

  def issue_label(issue) = "#{issue.id} (#{issue.created_at.year})"
  def same_time?(zammad_time, time) = zammad_time && (Time.zone.parse(zammad_time) - time).abs < 1
  def time(zammad_time) = zammad_time ? Time.zone.parse(zammad_time).strftime("%Y-%m-%d %H:%M") : "none"
  def say(text) = @out.puts(text)
end
