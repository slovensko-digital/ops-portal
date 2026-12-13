require "application_system_test_case"

class Admin::AiPromptsTest < ApplicationSystemTestCase
  setup do
    @admin = users(:one)
    @original_admin_emails = ENV["ADMIN_EMAILS"]
    ENV["ADMIN_EMAILS"] = @admin.email
  end

  teardown do
    # an edit not saved yet is saved as the page closes, that save would land in the next test
    assert_no_selector ".save-state", text: "Ukladá sa…"
    ENV["ADMIN_EMAILS"] = @original_admin_emails
  end

  test "admin edits the draft, it is saved as they type and kept after a reload" do
    login_as(@admin)
    visit_playground

    assert_selector "h1", text: "Testovanie promptu: Kontroly podnetu (generatechecks)"
    assert_field "Prompt", with: "checks prompt"
    assert_text "Rovnaký ako publikovaná verzia"

    fill_in "Prompt", with: "edited\nprompt"

    assert_text "Nepublikované zmeny"
    assert_draft_saved
    assert_equal [ "edited\nprompt", [ @admin.id ] ], ai_prompts(:generatechecks).draft.reload.then { [ it.content, it.editor_ids ] }
    assert_equal "checks prompt", Ai::Prompt.raw("generatechecks")

    refresh

    assert_field "Prompt", with: "edited\nprompt"
    assert_text "Nepublikované zmeny"
  end

  test "admin discards the changes of the draft, the discarded draft goes to the history" do
    login_as(@admin)
    visit_playground

    assert_button "Zahodiť zmeny", disabled: true
    fill_in "Prompt", with: "edited prompt"
    click_on "Zahodiť zmeny"

    within("dialog[open]") do
      assert_text "Zahodiť nepublikované zmeny?"
      click_on "Zrušiť"
    end

    assert_no_selector "dialog[open]"
    assert_field "Prompt", with: "edited prompt"

    click_on "Zahodiť zmeny"
    within("dialog[open]") { click_on "Zahodiť zmeny" }

    assert_text "Koncept je rovnaký ako publikovaná verzia. Zahodený koncept je v histórii."
    assert_field "Prompt", with: "checks prompt"
    assert_text "Rovnaký ako publikovaná verzia"
    assert_button "Zahodiť zmeny", disabled: true
    assert_equal [ "edited prompt", "discard", @admin ], Ai::PromptVersion.last.then { [ it.content, it.cause, it.author ] }
    assert_equal "checks prompt", ai_prompts(:generatechecks).reload.draft.content

    click_on "História"
    within(history_dialog) { within(first("li.version-item")) { assert_text "pred zahodením zmien · Jozef Mokry" } }
  end

  test "admin sees the diff from the published prompt only after opening it" do
    login_as(@admin)
    visit_playground

    fill_in "Prompt", with: "edited prompt"

    assert_no_selector ".diff-line"

    click_on "Nepublikované zmeny"

    within("dialog[open]") do
      assert_selector ".diff-del", text: "- checks prompt"
      assert_selector ".diff-add", text: "+ edited prompt"
      click_on "Zavrieť"
    end
    assert_no_selector "dialog[open]"
  end

  test "admin names a version of the draft and restores it after trying another prompt" do
    login_as(@admin)
    visit_playground

    fill_in "Prompt", with: "prompt v1"
    save_version("pred úpravou")

    assert_equal [ "prompt v1", "named", "pred úpravou", @admin ], Ai::PromptVersion.last.then { [ it.content, it.kind, it.name, it.author ] }

    fill_in "Prompt", with: "prompt v2"
    assert_draft_saved
    click_on "História"

    within(history_dialog) do
      within("li.version-item .version[aria-current=true]") { assert_text "pred úpravou" }
      assert_text "čo by zmenilo obnovenie"
      assert_selector ".diff-del", text: "- prompt v2"
      assert_selector ".diff-add", text: "+ prompt v1"

      click_on "predošlou verziou"

      assert_text "čo sa v nej zmenilo"
      assert_selector ".diff-del", text: "- checks prompt"
      assert_selector ".diff-add", text: "+ prompt v1"
      click_on "Obnoviť do konceptu"
    end

    assert_text "Koncept je teraz verzia"
    assert_field "Prompt", with: "prompt v1"
    assert_equal [ "prompt v2", "restore", @admin ], Ai::PromptVersion.last.then { [ it.content, it.cause, it.author ] }
    assert_equal "prompt v1", ai_prompts(:generatechecks).reload.draft.content

    click_on "História"
    within(history_dialog) do
      within("li.version-item .version[aria-current=true]") { assert_text "pred obnovením · Jozef Mokry" }
      assert_text "čo by zmenilo obnovenie"
    end
    select_version("pred úpravou")
    within(history_dialog) do
      assert_text "Koncept je rovnaký ako táto verzia."
      assert_button "Obnoviť do konceptu", disabled: true
    end
  end

  test "admin sees the changes another admin makes in the draft and a version they publish" do
    login_as(@admin)
    visit_playground
    prompt = ai_prompts(:generatechecks)

    prompt.draft.save_typed!("their prompt", by: users(:two), lock_version: 0)
    poll_draft

    assert_field "Prompt", with: "their prompt"
    assert_selector ".save-state", text: "Koncept naposledy upravil(a) Brian Queen"
    click_on "Publikovať…"
    within("dialog[open]") do
      assert_text "Koncept obsahuje aj zmeny, ktoré urobil(a) Brian Queen."
      click_on "Zrušiť"
    end

    prompt.publish!(by: users(:two), published_version_id: prompt.live_version.id, draft_lock_version: 1)
    poll_draft

    assert_text "Rovnaký ako publikovaná verzia"
    assert_text "Publikovaná verzia: #{I18n.l(Time.current, format: "%-d. %-m. %Y")}"
    assert_text "Brian Queen"
  end

  test "admin keeps their edit when another admin saved the draft meanwhile, the other draft goes to the history" do
    login_as(@admin)
    visit_playground
    ai_prompts(:generatechecks).draft.save_typed!("their prompt", by: users(:two), lock_version: 0)

    fill_in "Prompt", with: "my prompt"

    within(".conflict") do
      assert_text "Brian Queen uložil(a) koncept"
      click_on "Porovnať"
    end
    within("dialog[open]") do
      assert_selector ".diff-del", text: "- their prompt"
      assert_selector ".diff-add", text: "+ my prompt"
      click_on "Zavrieť"
    end
    assert_button "Publikovať…", disabled: true

    click_on "Ponechať moje úpravy"

    assert_no_selector ".conflict"
    assert_draft_saved
    assert_equal "my prompt", ai_prompts(:generatechecks).reload.draft.content
    assert_equal [ "their prompt", "conflict", users(:two) ], Ai::PromptVersion.last.then { [ it.content, it.cause, it.author ] }
    click_on "História"
    within(history_dialog) { within(first("li.version-item")) { assert_text "prepísaná pri súbehu · Brian Queen" } }
  end

  test "admin takes the draft another admin saved meanwhile, their own edit goes to the history" do
    login_as(@admin)
    visit_playground
    ai_prompts(:generatechecks).draft.save_typed!("their prompt", by: users(:two), lock_version: 0)

    fill_in "Prompt", with: "my prompt"
    within(".conflict") { click_on "Prevziať uložený koncept" }

    assert_no_selector ".conflict"
    assert_field "Prompt", with: "their prompt"
    assert_selector ".save-state", text: "Koncept naposledy upravil(a) Brian Queen"
    assert_equal "their prompt", ai_prompts(:generatechecks).reload.draft.content
    assert_equal [ "my prompt", "conflict", @admin ], Ai::PromptVersion.last.then { [ it.content, it.cause, it.author ] }
  end

  test "admin copies the edited prompt" do
    login_as(@admin)
    visit_playground
    # headless Chrome has no clipboard access, record what the page writes to it
    execute_script "navigator.clipboard.writeText = async (text) => { window.copiedText = text }"

    fill_in "Prompt", with: "edited prompt\n{{ CATEGORIES_TABLE }}"
    click_on "Kopírovať"

    assert_button "✔ Skopírované"
    assert_equal "edited prompt\n{{ CATEGORIES_TABLE }}", evaluate_script("window.copiedText")
    assert_button "Kopírovať"
  end

  test "admin publishes the edited prompt and production sends it from then on" do
    login_as(@admin)
    visit_playground

    assert_text "Publikovaná verzia: #{I18n.l(ai_prompt_publications(:generatechecks_live).published_at, format: "%-d. %-m. %Y %H:%M")}"
    click_on "Publikovať…"
    within("dialog[open]") do
      assert_text "Koncept je rovnaký ako publikovaná verzia, nie je čo publikovať."
      assert_button "Publikovať", disabled: true
      click_on "Zrušiť"
    end

    fill_in "Prompt", with: "edited checks prompt"
    click_on "Publikovať…"
    within("dialog[open]") do
      assert_selector ".diff-del", text: "- checks prompt"
      assert_selector ".diff-add", text: "+ edited checks prompt"
      fill_in "Čo sa zmenilo (nepovinné)", with: "kratší prompt"
      click_on "Publikovať"
    end

    assert_text "Koncept je publikovaný, produkcia ho posiela od teraz."
    assert_field "Prompt", with: "edited checks prompt"
    assert_no_text "Nepublikované zmeny"
    assert_text "Publikovaná verzia: #{I18n.l(Time.current, format: "%-d. %-m. %Y")}"
    assert_text "Jozef Mokry · kratší prompt"
    assert_text "Rovnaký ako publikovaná verzia"
    click_on "História"
    within(first("#prompt_versions li.version-item")) do
      assert_text "Publikovaná"
      assert_text "pri publikovaní · Jozef Mokry"
    end
    assert_equal "edited checks prompt", Ai::Prompt.raw("generatechecks")
  end

  test "admin's publish is refused when another version was published since the page was loaded" do
    login_as(@admin)
    visit_playground
    fill_in "Prompt", with: "my prompt"
    assert_draft_saved
    prompt = ai_prompts(:generatechecks)
    # another admin published the draft as it was before this admin's edit
    prompt.publications.create!(version: prompt.versions.create!(content: "other admin's prompt", kind: "published"), published_by: users(:two))

    click_on "Publikovať…"
    within("dialog[open]") { click_on "Publikovať" }

    assert_text "Koncept nie je publikovaný: medzitým niekto publikoval inú verziu."
    assert_field "Prompt", with: "my prompt"
    click_on "Nepublikované zmeny"
    within("dialog[open]") do
      assert_selector ".diff-del", text: "- other admin's prompt"
      assert_selector ".diff-add", text: "+ my prompt"
    end
    assert_equal "other admin's prompt", Ai::Prompt.raw("generatechecks")
  end

  test "admin reads the prompt rendered as markdown, its HTML as text, and the page remembers the view" do
    login_as(@admin)
    visit_playground

    fill_in "Prompt", with: "# Kontroly\n\nPozor na <b>tučné</b>.\n\n---\n\n- slušne\n- k veci"
    click_on "Markdown"

    within(".markdown-view") do
      assert_selector "h1", text: "Kontroly"
      assert_text "Pozor na <b>tučné</b>."
      assert_no_selector "b"
      assert_selector "hr"
      assert_selector "li", count: 2
    end
    assert_no_field "Prompt"
    assert_draft_saved

    refresh

    assert_selector ".markdown-view h1", text: "Kontroly"
    click_on "Text"
    assert_no_selector ".markdown-view"
    assert_field "Prompt", with: "# Kontroly\n\nPozor na <b>tučné</b>.\n\n---\n\n- slušne\n- k veci"
  end

  test "admin switches between the prompts, each with its own draft" do
    login_as(@admin)
    visit_playground

    within(".prompt-tabs") { click_on "Moderovanie komentárov" }

    assert_selector "h1", text: "Testovanie promptu: Moderovanie komentárov (moderatecomments)"
    assert_field "Prompt", with: "moderate comments prompt"

    within(".prompt-tabs") { click_on "Návrhy podnetu z fotiek" }

    assert_selector "h1", text: "Testovanie promptu: Návrhy podnetu z fotiek (generatesuggestions)"
    fill_in "Prompt", with: "Navrhni kategórie."
    assert_draft_saved
    assert_equal "Navrhni kategórie.", ai_prompts(:generatesuggestions).reload.draft.content
    assert_equal "checks prompt", ai_prompts(:generatechecks).reload.draft.content
  end

  test "the playground is not available to users who are not admins" do
    login_as(users(:two))

    visit admin_ai_prompt_path("generatechecks")

    assert_no_selector "h1", text: "Testovanie promptu"
  end

  private

  # runs what the page does every 10 seconds
  def poll_draft
    execute_script <<~JS
      const element = document.querySelector("[data-controller=ai-prompt-playground]")
      Stimulus.getControllerForElementAndIdentifier(element, "ai-prompt-playground").poll()
    JS
  end

  def assert_draft_saved
    assert_selector ".save-state", text: "✓ Koncept uložený"
  end

  def save_version(name)
    click_on "Uložiť verziu…"
    within("dialog[open]") do
      fill_in "Názov verzie", with: name
      click_on "Uložiť verziu"
    end
    assert_text "Verzia „#{name}“ je v histórii."
  end

  # The view is kept in localStorage, start every test without it
  def visit_playground(prompt_name = "generatechecks")
    visit admin_ai_prompt_path(prompt_name)
    execute_script "localStorage.clear()"
    refresh
  end

  def history_dialog
    find("dialog#history_dialog[open]")
  end

  # Selects the newest version with the text in the history dialog.
  def select_version(text)
    within(history_dialog) { find("li.version-item", text:, match: :first).find("button").click }
  end
end
