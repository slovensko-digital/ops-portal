require "application_system_test_case"

class ResponsibleSubjectIssueCreationTest < ApplicationSystemTestCase
  ALERT = "Ako zodpovedný subjekt nemôžete pridávať podnety, otázky ani pochvaly."

  setup do
    @user = users(:responsible_subject)
    login_via_magic_link(@user.email)
  end

  test "a responsible subject user does not see the buttons to post an issue, a question or a praise" do
    visit root_path

    assert_no_link "Nahlásiť podnet"
    assert_no_link "Neodoslaný podnet"
    assert_no_link "Položiť otázku"
    assert_no_link "Dať pochvalu"
  end

  test "a responsible subject user opening the new issue, question or praise page is sent to the homepage" do
    [ new_issues_draft_path, new_question_issues_drafts_path, new_praise_path ].each do |path|
      visit path

      assert_current_path root_path
      assert_selector ".flash-message-container", text: ALERT
    end
  end

  test "a responsible subject user cannot continue a draft started before" do
    draft = Issues::Draft.create!(author: @user, issue_type: :issue)

    visit issues_draft_summary_path(draft)

    assert_current_path root_path
    assert_selector ".flash-message-container", text: ALERT
    refute draft.reload.submitted?
  end
end
