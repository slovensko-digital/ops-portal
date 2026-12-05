require "test_helper"

class Profiles::SendVerificationCodeJobTest < ActiveJob::TestCase
  SMS_ENV = Profiles::SendVerificationCodeJob::REQUIRED_ENV.index_with { "value" }.merge("AWS_REGION" => "eu-central-1", "PREVIEW_ID" => nil).freeze
  NO_SMS_ENV = SMS_ENV.merge("AWS_ACCESS_KEY_ID" => nil).freeze

  setup do
    @user = users(:non_full_access)
  end

  test "sends the new verification code by SMS" do
    client = Aws::PinpointSMSVoiceV2::Client.new(stub_responses: true, region: "eu-central-1")

    with_env(SMS_ENV) do
      Aws::PinpointSMSVoiceV2::Client.stub(:new, client) do
        Profiles::SendVerificationCodeJob.perform_now(@user, "+421123456789")
      end
    end

    code = @user.reload.phone_verification_code
    params = client.api_requests.sole[:params]
    assert_equal "+421123456789", params[:destination_phone_number]
    assert_includes params[:message_body], code
  end

  test "retries when AWS rejects the credentials, also in a preview" do
    client = Aws::PinpointSMSVoiceV2::Client.new(stub_responses: true, region: "eu-central-1")
    client.stub_responses(:send_text_message, "AccessDeniedException")

    with_env(SMS_ENV.merge("PREVIEW_ID" => "p123")) do
      Aws::PinpointSMSVoiceV2::Client.stub(:new, client) do
        assert_enqueued_with(job: Profiles::SendVerificationCodeJob) do
          Profiles::SendVerificationCodeJob.perform_now(@user, "+421123456789")
        end
      end
    end
  end

  test "in a preview without SMS configured only generates the verification code" do
    with_env(NO_SMS_ENV.merge("PREVIEW_ID" => "p123")) do
      Aws::PinpointSMSVoiceV2::Client.stub(:new, -> { flunk "no SMS client expected" }) do
        Profiles::SendVerificationCodeJob.perform_now(@user, "+421123456789")
      end
    end

    assert_match(/\A\d{5}\z/, @user.reload.phone_verification_code)
  end

  test "outside development and a preview reports missing SMS configuration to Rollbar without retrying" do
    reported = []

    with_env(NO_SMS_ENV) do
      Rollbar.stub(:error, ->(error, **) { reported << error }) do
        assert_no_enqueued_jobs do
          Profiles::SendVerificationCodeJob.perform_now(@user, "+421123456789")
        end
      end
    end

    assert_instance_of Profiles::SendVerificationCodeJob::NotConfiguredError, reported.sole
  end

  test "SMS is configured when every required variable is set" do
    with_env(SMS_ENV) do
      assert Profiles::SendVerificationCodeJob.sms_configured?
    end
  end

  test "SMS is not configured when a required variable is unset" do
    with_env(SMS_ENV.merge("AWS_SECRET_ACCESS_KEY" => nil)) do
      assert_not Profiles::SendVerificationCodeJob.sms_configured?
    end
  end

  test "SMS is not configured when a required variable is blank" do
    with_env(SMS_ENV.merge("AWS_REGION" => "")) do
      assert_not Profiles::SendVerificationCodeJob.sms_configured?
    end
  end

  test "SMS is skipped only without configuration where the Rails console is reachable" do
    with_env(NO_SMS_ENV.merge("PREVIEW_ID" => "p123")) do
      assert Profiles::SendVerificationCodeJob.sms_skipped?
    end

    with_env(SMS_ENV.merge("PREVIEW_ID" => "p123")) do
      assert_not Profiles::SendVerificationCodeJob.sms_skipped?
    end

    with_env(NO_SMS_ENV) do
      assert_not Profiles::SendVerificationCodeJob.sms_skipped?
    end
  end
end
