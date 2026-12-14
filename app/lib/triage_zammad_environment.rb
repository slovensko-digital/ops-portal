module TriageZammadEnvironment
  OPS_PORTAL_ARTICLE_TAG = "[[ops portal]]"
  RESPONSIBLE_SUBJECT_ARTICLE_TAG = "[[pre zodpovedny subjekt]]"

  def self.client
    @client ||= ZammadApiClient.new(
      url: ENV.fetch("TRIAGE_ZAMMAD_URL"),
      http_token: ENV.fetch("TRIAGE_ZAMMAD_API_TOKEN")
    )
  end

  def self.import_client
    @import_client ||= ZammadApiClient.new(
      url: ENV.fetch("TRIAGE_ZAMMAD_URL"),
      http_token: ENV.fetch("TRIAGE_ZAMMAD_API_TOKEN"),
      import: true
    )
  end

  # manages groups, roles and triggers, which the portal's token can't (responsible_subjects:pre_activate, the import)
  def self.admin_client
    ZammadApiClient.new(url: ENV.fetch("TRIAGE_ZAMMAD_URL"), http_token: ENV.fetch("TRIAGE_ZAMMAD_ADMIN_API_TOKEN"))
  end
end
