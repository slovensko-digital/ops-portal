module SmsEnvironment
  REQUIRED_ENV = %w[
    AWS_ACCESS_KEY_ID
    AWS_SECRET_ACCESS_KEY
    AWS_REGION
    AWS_PINPOINT_PROTECT_CONFIGURATION_ID
  ].freeze

  def self.configured?
    REQUIRED_ENV.all? { |name| ENV[name].present? }
  end
end
