# A PR preview runs with RAILS_ENV=production and PREVIEW_ID set (preview/compose.portal.yml),
# so Rails.env cannot tell it apart from production.
module Preview
  extend self

  def enabled?
    id.present?
  end

  def id
    ENV["PREVIEW_ID"]
  end
end
