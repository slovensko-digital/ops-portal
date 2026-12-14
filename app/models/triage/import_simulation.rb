# Imports an archived municipality's issues into Triage (Triage::ArchivedIssuesImport) while citizens keep reporting and
# commenting issues in an active one, then checks that the import ran in import mode and the rest of Triage did not:
#
#   imported  every issue is in Triage, out of the archive and still hidden on the portal, no webhook of Triage came
#             back for it, no notification or email mentions it (Mailpit), none of its jobs failed; a sample of them in
#             Triage: the ticket and its articles keep their created_at, no trigger added an article
#   traffic   the ticket of a new issue is routed by its 700 trigger, its comment reaches Triage, emails mention it
#
# It pre-activates the municipality first (ResponsibleSubjects::PreActivation) with the agent (the volunteer of the
# seeds), who owns the imported tickets then, so an email Triage sent them about one would show in Mailpit, as one
# about a new issue does.
#
# Local development and PR previews only, it creates issues, comments and subscriptions:
#
#   bin/rails triage:simulate_import MUNICIPALITY_ID=<archived> TRAFFIC_MUNICIPALITY_ID=<active BASIC>
#
# or in a console (bin/preview console pNNN portal): Triage::ImportSimulation.new(...).run
class Triage::ImportSimulation
  COMMENT = "Simulácia importu: komentár, ktorý bol napísaný ešte pred archiváciou."
  SYNC_JOBS = %w[SyncIssueToTriageJob SyncIssueActivitiesToTriageJob SyncIssueActivityObjectToTriageJob].freeze
  TICKET_OR_ISSUE = %r{\b[TRU]-0*(\d+)\b|/dopyty/(\d+)}

  # traffic: new issues, one every `every` while the import runs; sample: imported issues checked in Triage
  def initialize(municipality:, traffic_municipality:, traffic: 10, every: 30.seconds, sample: 30, timeout: 6.hours,
                 agent_email: ENV.fetch("TRIAGE_ZAMMAD_AGENT_EMAIL", "dobrovolnik@example.org"),
                 mailpit_url: ENV["MAILPIT_URL"] || (Preview.enabled? ? "http://mailpit:8025" : "http://localhost:8025"),
                 admin_client: TriageZammadEnvironment.admin_client, out: $stdout)
    raise "Only for local development and PR previews" unless Rails.env.local? || Preview.enabled?

    @municipality = municipality
    @traffic_municipality = traffic_municipality
    @traffic_count = traffic
    @every = every
    @sample = sample
    @timeout = timeout
    @agent_email = agent_email
    @mailpit = Faraday.new(url: mailpit_url) do |conn|
      conn.request :authorization, :basic, "ops", ENV["PORTAL_PASSWORD"] if ENV["PORTAL_PASSWORD"].present?
      conn.response :json
      conn.response :raise_error
    end
    @admin_client = admin_client
    @import = Triage::ArchivedIssuesImport.new(municipality: municipality, client: admin_client)
    @client = TriageZammadEnvironment.client
    @out = out
    @results = []
    @traffic = []
  end

  # true when every check passed
  def run
    pre_activate
    @import.validate!
    @template = @traffic_municipality.issues.where.not(state: Issues::State.archived).joins(:photos_attachments).first
    raise "#{@traffic_municipality.name} has no issue with a photo to copy" unless @template

    @imported_ids = prepare_imported_issues
    @started_at = Time.current

    say "Importing #{@imported_ids.size} issues of #{@municipality.name}, a new issue in #{@traffic_municipality.name} " \
      "every #{@every.inspect} meanwhile (#{@traffic_count} at most)"
    @import.run!
    run_traffic_until_imported
    say "Waiting for the last comments of the new issues, Triage's webhooks and emails..."
    wait_until(5.minutes) { @traffic.all? { |issue| issue.comments.reload.all?(&:triage_external_id) } }
    sleep 20

    check_imported
    @imported_ids.sample(@sample).each { |id| check_imported_in_triage(Issue.find(id)) }
    @traffic.each { |issue| check_traffic(issue.reload) }
    report
  end

  private

  # a subscription of its author, and a comment of the past for an issue without any, to see that neither shows up now
  def prepare_imported_issues
    say "Subscribing the authors of #{@import.issues.count} issues to them..."
    @import.issues.includes(:author, :activities).find_each do |issue|
      issue.author.subscribe_to(issue) if issue.author && !issue.subscriptions.exists?(subscriber: issue.author)
      next if issue.activities.any?

      commented_at = issue.created_at + 2.days
      comment = Issues::UserComment.new(text: COMMENT, user_author: issue.author, created_at: commented_at, updated_at: commented_at)
      comment.build_activity(issue: issue, type: Issues::CommentActivity, created_at: commented_at, updated_at: commented_at)
      comment.save!
    end
    @import.issues.pluck(:id)
  end

  def pre_activate
    ResponsibleSubjects::PreActivation.new(municipality_id: @municipality.id, triage_agent_email: @agent_email, client: @admin_client,
      log: ->(message) { say message }).call
  end

  def run_traffic_until_imported
    deadline = @timeout.from_now
    next_issue_at = Time.current
    next_progress_at = Time.current
    loop do
      if @traffic.size < @traffic_count && Time.current >= next_issue_at
        @traffic << report_issue(@traffic.size)
        next_issue_at = @every.from_now
      end
      @traffic.each { |issue| comment_on(issue) if issue.reload.triage_external_id && issue.comments.none? }

      imported = imported_scope.where("triage_external_id IS NOT NULL OR resolution_external_id IS NOT NULL").count
      pending = unfinished_sync_jobs
      if Time.current >= next_progress_at
        say "  #{Time.current.strftime("%H:%M:%S")} imported #{imported}/#{@imported_ids.size}, #{pending} sync jobs " \
          "to run, #{failed_sync_jobs.size} failed, #{@traffic.size} new issues"
        next_progress_at = 1.minute.from_now
      end
      break if imported == @imported_ids.size && pending.zero? && @traffic.size == @traffic_count
      break say("  timed out after #{@timeout.inspect}") if Time.current > deadline

      sleep 2
    end
  end

  # as Issues::Draft#publish! does
  def report_issue(n)
    issue = Issue.new(
      @template.attributes.slice(*%w[category_id subcategory_id subtype_id latitude longitude municipality_id
        municipality_district_id responsible_subject_id], *@template.attributes.keys.grep(/\Aaddress_/)).merge(
        issue_type: :issue,
        title: "Simulácia importu: nový podnet #{n + 1}",
        description: "Nový podnet nahlásený počas importu archivovanej obce #{@municipality.name}.",
        author: @template.author,
        state: Issues::State.find_by!(key: "waiting")
      )
    )
    issue.photos.attach(@template.photos.first.blob)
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
  end

  def check_imported
    label = "imported #{@imported_ids.size} issues"
    ticket_ids = imported_scope.pluck(:triage_external_id, :resolution_external_id).flatten.compact.to_set
    in_triage = imported_scope.where("triage_external_id IS NOT NULL OR resolution_external_id IS NOT NULL").count
    archived = imported_scope.where(state: Issues::State.archived).count
    visible = Issue.searchable.where(id: @imported_ids).count
    webhooks = portal_jobs.count { |job| ticket_ids.include?(job.serialized_params.dig("arguments", 0)) }
    notified = notification_jobs.count { |job| mentioned_ids(job.serialized_params.to_json, gids: true).intersect?(imported_set) }
    failed = failed_sync_jobs

    check label, "#{in_triage} in Triage", in_triage == @imported_ids.size
    check label, "out of the archive (#{archived} still archived)", archived.zero?
    check label, "hidden on the portal (#{visible} visible)", visible.zero?
    check label, "no webhook of Triage back to the portal (#{webhooks})", webhooks.zero?
    check label, "no notification of their subscribers (#{notified} jobs)", notified.zero?
    failed.group_by { |job| job.error.to_s[0, 120] }.each { |error, jobs| say "    #{jobs.size} failed: #{error}" }
    check label, "no failed sync job (#{failed.size})", failed.empty?
    emails = emails_since_start
    if emails
      about_imported = emails.select { |email| email[:ids].intersect?(imported_set) }
      about_imported.first(5).each { |email| say "    #{email[:to]}: #{email[:subject]}" }
      check label, "no email mentions them (#{about_imported.size} of #{emails.size} emails since the start)", about_imported.empty?
    end
  end

  def check_imported_in_triage(issue)
    label = "imported #{issue_label(issue)}"
    ticket_id = issue.resolution_external_id || issue.triage_external_id
    return check(label, "in Triage", false) unless ticket_id

    ticket = @client.raw_api_request(:get, "tickets/#{ticket_id}")
    articles = @client.raw_api_request(:get, "ticket_articles/by_ticket/#{ticket_id}")
    synced = issue.activities.includes(:activity_object).map(&:activity_object).select { |o| o.try(:triage_external_id) }
    mismatched = synced.reject do |object|
      article = articles.find { |a| a["id"] == object.triage_external_id }
      article && same_time?(article["created_at"], object.created_at)
    end

    check label, "ticket created_at #{time(ticket["created_at"])} = the issue's, " \
      "#{synced.size - mismatched.size}/#{synced.size} articles' = their comments'",
      same_time?(ticket["created_at"], issue.created_at) && mismatched.empty?
    check label, "no trigger article (#{articles.size} articles, #{synced.size + 1} sent)", articles.size == synced.size + 1
  end

  def check_traffic(issue)
    label = "traffic #{issue_label(issue)}"
    return check(label, "reached Triage", false) unless issue.triage_external_id

    ticket = @client.raw_api_request(:get, "tickets/#{issue.triage_external_id}")
    group = @client.get_groups.find { |g| g.id == ticket["group_id"] }&.name
    emails = emails_since_start&.select { |email| email[:ids].include?(issue.id) }

    check label, "routed by its 700 trigger, group #{group}", group != ZammadApiClient::DEFAULT_GROUP
    check label, "its comment reached Triage", issue.comments.any? && issue.comments.all?(&:triage_external_id)
    check label, "#{emails.size} emails (#{emails.map { _1[:subject].truncate(40) }.uniq.join(", ")})", emails.any? if emails
  end

  def imported_scope = Issue.where(id: @imported_ids)
  def imported_set = @imported_set ||= @imported_ids.to_set

  def unfinished_sync_jobs = GoodJob::Job.where(job_class: SYNC_JOBS, finished_at: nil).count

  # discarded after their retries (ApplicationJob), those still retrying count as unfinished
  def failed_sync_jobs = GoodJob::Job.discarded.where(job_class: SYNC_JOBS).where(created_at: @started_at..).to_a

  def portal_jobs = GoodJob::Job.where("job_class LIKE 'Triage::%'").where(created_at: @started_at..).to_a

  def notification_jobs
    GoodJob::Job.where("job_class LIKE 'Notifications::%' OR job_class = 'ActionMailer::MailDeliveryJob'")
      .where(created_at: @started_at..).to_a
  end

  # the issues a text names: tickets (T-, R-, U-<issue id>), portal links, and with gids: Issue and IssueSubscription
  def mentioned_ids(text, gids: false)
    ids = text.scan(TICKET_OR_ISSUE).flatten.compact.map(&:to_i).to_set
    return ids unless gids

    ids.merge(text.scan(%r{gid://[^/]+/Issue/(\d+)}).flatten.map(&:to_i))
    subscription_ids = text.scan(%r{gid://[^/]+/IssueSubscription/(\d+)}).flatten.map(&:to_i)
    ids.merge(IssueSubscription.where(id: subscription_ids).pluck(:issue_id))
  end

  # the emails Mailpit caught since the start, with the issues they name, nil when Mailpit doesn't answer
  def emails_since_start
    return @emails if defined?(@emails)

    @emails = begin
      messages = []
      start = 0
      loop do
        page = @mailpit.get("api/v1/messages", start: start, limit: 500).body
        messages.concat(page["messages"])
        start += page["messages"].size
        break if page["messages"].empty? || start >= page["total"] || Time.zone.parse(page["messages"].last["Created"]) < @started_at
      end
      messages.select { |m| Time.zone.parse(m["Created"]) >= @started_at }.map do |message|
        full = @mailpit.get("api/v1/message/#{message["ID"]}").body
        text = [ message["Subject"], full["Text"], full["HTML"] ].join("\n")
        { to: message["To"].map { _1["Address"] }.join(", "), subject: message["Subject"], ids: mentioned_ids(text) }
      end
    end
  rescue Faraday::Error => e
    check "emails", "Mailpit at #{@mailpit.url_prefix} answers (#{e.message})", false
    @emails = nil
  end

  def wait_until(timeout)
    deadline = timeout.from_now
    sleep 2 until yield || Time.current > deadline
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
