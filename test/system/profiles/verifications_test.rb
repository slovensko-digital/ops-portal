require "application_system_test_case"

class Profiles::VerificationsTest < ApplicationSystemTestCase
  NO_SMS_ENV = Profiles::SendVerificationCodeJob::REQUIRED_ENV.index_with(nil).freeze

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

    click_button "Vyžiadať overovací kód"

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

  test "phone verification and code screens show how to read the code in a preview without SMS configured" do
    user = users(:non_full_access)
    login_as(user)

    with_env(NO_SMS_ENV.merge("PREVIEW_ID" => "p123")) do
      visit new_profile_verification_path
      assert_text "V tomto prostredí sa SMS neposielajú."
      assert_text "bin/preview console p123 portal"
      assert_text "User.find(#{user.id}).phone_verification_code"

      visit code_profile_verification_path
      assert_text "V tomto prostredí sa SMS neposielajú."
      assert_text "bin/preview console p123 portal"
    end
  end

  test "user can close the SMS warning to see the screen as it is in production" do
    login_as(users(:non_full_access))

    with_env(NO_SMS_ENV.merge("PREVIEW_ID" => "p123")) do
      visit new_profile_verification_path
      assert_text "V tomto prostredí sa SMS neposielajú."

      click_button "Zavrieť upozornenie"

      assert_no_text "V tomto prostredí sa SMS neposielajú."
      assert_selector "h1", text: "Overenie totožnosti"
      assert_field "Telefónne číslo*"
    end
  end

  test "phone verification and code screens have no SMS warning outside development and a preview" do
    login_as(users(:non_full_access))

    with_env(NO_SMS_ENV.merge("PREVIEW_ID" => nil)) do
      visit new_profile_verification_path
      assert_selector "h1", text: "Overenie totožnosti"
      assert_no_text "V tomto prostredí sa SMS neposielajú."

      visit code_profile_verification_path
      assert_selector "h1", text: "Zadajte kód"
      assert_no_text "V tomto prostredí sa SMS neposielajú."
    end
  end
end
