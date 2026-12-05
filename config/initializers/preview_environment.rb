# A PR preview runs with RAILS_ENV=production and PREVIEW_ID set (preview/compose.portal.yml),
# so Rails.env.production? is true there too and Rails.env.preview? tells it apart.
module PreviewEnvironment
  def preview?
    ENV["PREVIEW_ID"].present?
  end
end

ActiveSupport::EnvironmentInquirer.include(PreviewEnvironment)
