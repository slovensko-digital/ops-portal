require "application_system_test_case"

class Profiles::VerificationsTest < ApplicationSystemTestCase
  SMS_ENV = {
    "AWS_ACCESS_KEY_ID" => "key",
    "AWS_SECRET_ACCESS_KEY" => "secret",
    "AWS_REGION" => "eu-central-1",
    "AWS_PINPOINT_PROTECT_CONFIGURATION_ID" => "protect-test"
  }.freeze

  test "logged in user can request verification code with phone number" do
    user = users(:non_full_access)
    login_as(user)

    visit new_profile_verification_path

    assert_selector "h1", text: "Overenie totožnosti"
    assert_text "Aby ste mohli využívať všetky funkcie portálu"
    assert_text "Telefónne číslo sa použije len na toto overenie"

    # Record initial state
    initial_attempts = user.phone_verification_attempts

    fill_in "Telefónne číslo*", with: "+421123456789"

    click_button "Vyžiadať bezpečnostný kód"

    assert_current_path code_profile_verification_path

    # Verify record_phone_verification_attempt happened correctly
    user.reload

    # Check that phone_verification_attempts was incremented
    assert_equal initial_attempts + 1, user.phone_verification_attempts,
      "Phone verification attempts should be incremented (record_phone_verification_attempt was called)"

    # Check that phone_verification_attempted_at was set
    assert_not_nil user.phone_verification_attempted_at,
      "Phone verification attempt timestamp should be set (record_phone_verification_attempt was called)"
    assert user.phone_verification_attempted_at > 1.minute.ago,
      "Timestamp should be recent"

    # Check that phone_verification_code_attempts was reset to 0
    assert_equal 0, user.phone_verification_code_attempts,
      "Code attempts should be reset to 0 (record_phone_verification_attempt was called)"
  end

  test "phone verification form warns that no SMS will come when SMS is not configured" do
    login_as(users(:non_full_access))

    with_env(SMS_ENV.merge("AWS_PINPOINT_PROTECT_CONFIGURATION_ID" => nil)) do
      visit new_profile_verification_path

      assert_text "V tomto prostredí sa SMS neposielajú."
    end
  end

  test "phone verification form in a preview tells how to read the code in the rails console when SMS is not configured" do
    user = users(:non_full_access)
    login_as(user)

    with_env(SMS_ENV.merge("AWS_ACCESS_KEY_ID" => nil, "PREVIEW_ID" => "p123")) do
      visit new_profile_verification_path

      assert_text "Kód následne získate cez Rails Console."
      assert_selector "pre", text: "bin/preview console p123 portal"
      assert_selector "pre", text: "User.find(#{user.id}).phone_verification_code"
    end
  end

  test "code form in a preview tells how to read the code in the rails console when SMS is not configured" do
    user = users(:non_full_access)
    login_as(user)

    with_env(SMS_ENV.merge("AWS_ACCESS_KEY_ID" => nil, "PREVIEW_ID" => "p123")) do
      visit code_profile_verification_path

      assert_selector "h1", text: "Zadajte kód"
      assert_text "V tomto prostredí sa SMS neposielajú."
      assert_text "Bezpečnostný kód sa vytvoril, ale SMS s ním vám nepríde."
      assert_text "Kód získate cez Rails Console."
      assert_selector "pre", text: "User.find(#{user.id}).phone_verification_code"
    end
  end

  test "phone verification form has no SMS warning when SMS is configured" do
    login_as(users(:non_full_access))

    with_env(SMS_ENV) do
      visit new_profile_verification_path

      assert_selector "h1", text: "Overenie totožnosti"
      assert_no_text "V tomto prostredí sa SMS neposielajú."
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
