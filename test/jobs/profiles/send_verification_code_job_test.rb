require "test_helper"

class Profiles::SendVerificationCodeJobTest < ActiveJob::TestCase
  SMS_ENV = Profiles::SendVerificationCodeJob::REQUIRED_ENV.index_with { "value" }.merge("AWS_REGION" => "eu-central-1").freeze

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

  test "only generates the verification code when SMS is not configured" do
    with_env(SMS_ENV.merge("AWS_ACCESS_KEY_ID" => nil)) do
      Aws::PinpointSMSVoiceV2::Client.stub(:new, -> { flunk "no SMS client expected" }) do
        Profiles::SendVerificationCodeJob.perform_now(@user, "+421123456789")
      end
    end

    assert_match(/\A\d{5}\z/, @user.reload.phone_verification_code)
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

  private

  def with_env(vars)
    old = vars.keys.index_with { |key| ENV[key] }
    vars.each { |key, value| ENV[key] = value }
    yield
  ensure
    old.each { |key, value| ENV[key] = value }
  end
end
