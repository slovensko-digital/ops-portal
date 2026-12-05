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

  def self.missing_env
    REQUIRED_ENV.select { |name| ENV[name].blank? }
  end

  # Locally and in a preview without SMS configured the job only creates the code,
  # the user reads it in the Rails console.
  def self.sms_skipped?
    missing_env.any? && (Rails.env.development? || Rails.env.preview?)
  end

  def perform(user, phone_number)
    sms_skipped = self.class.sms_skipped?
    missing_env = self.class.missing_env
    raise NotConfiguredError, "SMS is not configured, missing #{missing_env.join(", ")}" if !sms_skipped && missing_env.any?

    user.regenerate_phone_verification_code!
    return if sms_skipped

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
