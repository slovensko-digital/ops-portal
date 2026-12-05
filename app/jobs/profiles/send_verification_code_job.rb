class Profiles::SendVerificationCodeJob < ApplicationJob
  class NotConfiguredError < StandardError; end

  queue_as :default
  queue_with_priority ASAP

  # a retry does not set a missing variable, so the error goes to Rollbar right away (after_discard)
  discard_on NotConfiguredError

  REQUIRED_ENV = %w[
    AWS_ACCESS_KEY_ID
    AWS_SECRET_ACCESS_KEY
    AWS_REGION
    AWS_PINPOINT_PROTECT_CONFIGURATION_ID
  ].freeze

  def self.sms_configured?
    REQUIRED_ENV.all? { |name| ENV[name].present? }
  end

  # Locally and in a preview without SMS configured the job only creates the code,
  # the user reads it in the Rails console.
  def self.sms_skipped?
    !sms_configured? && (Rails.env.development? || Rails.env.preview?)
  end

  def perform(user, phone_number)
    user.regenerate_phone_verification_code!
    return if self.class.sms_skipped?
    raise NotConfiguredError, "SMS is not configured" if !self.class.sms_configured?

    client = Aws::PinpointSMSVoiceV2::Client.new
    client.send_text_message(
      {
        destination_phone_number: phone_number,
        origination_identity: "OPS",
        message_body: "Overovací kód pre Odkaz pre starostu: #{user.phone_verification_code}\n\n@#{ENV['APP_HOST']} ##{user.phone_verification_code}",
        message_type: "TRANSACTIONAL",
        protect_configuration_id: ENV["AWS_PINPOINT_PROTECT_CONFIGURATION_ID"]
      }
    )
  end
end
