require "application_system_test_case"

class Admin::AiPromptsTest < ApplicationSystemTestCase
  setup do
    @admin = users(:one)
    @original_admin_emails = ENV["ADMIN_EMAILS"]
    ENV["ADMIN_EMAILS"] = @admin.email

    @live = ai_prompt_versions(:generatechecks_live).content

    Rails.cache.delete("gemini/models")
    stub_request(:get, %r{generativelanguage\.googleapis\.com/v1beta/models\?}).to_return(
      body: file_fixture("webmock/gemini/models.json").read,
      headers: { "Content-Type" => "application/json" }
    )
  end

  teardown do
    # an edit not saved yet is saved as the page closes, that save would land in the next test
    assert_no_selector ".save-state", text: "Ukladá sa…"
    ENV["ADMIN_EMAILS"] = @original_admin_emails
    WebMock.reset!
  end

  test "admin runs the saved test cases in the background against an edited prompt and another model" do
    request_bodies = []
    stub_request(:post, %r{/models/gemini-2\.5-pro:generateContent})
      .with {
        request_bodies << JSON.parse(it.body)
        sleep 0.5 # long enough to see the cases being evaluated
      }
      .to_return(body: file_fixture("webmock/gemini/checks-parking.json").read, headers: { "Content-Type" => "application/json" })
    login_as(@admin)

    visit_playground

    assert_selector "h1", text: "Testovanie promptu: Kontroly podnetu (generatechecks)"
    assert_field "Úvod", with: "checks prompt\n\n---"
    assert_no_text "Nepublikované zmeny"

    assert_select "Model", selected: "gemini-2.5-flash (produkcia) · 0,30 $ / 2,50 $ za 1M tokenov"

    fill_in "Úvod", with: "edited\nprompt"
    select "gemini-2.5-pro · 1,25 $ / 10,00 $ za 1M tokenov", from: "Model"
    click_on "Spustiť všetky testy"

    assert_button "Vyhodnocujú sa testy…", disabled: true
    within(test_case(:parking)) { assert_selector ".result-running .spinner" }

    within(test_case(:parking)) { assert_text "✔ Prešiel" }
    within(test_case(:pothole)) do
      assert_text "✘ Neprešiel"
      assert_text "Navyše: Parkovanie"
    end
    assert_text "Prešlo 1 z 2 · cena 0,009 $ · ≈ 4,5 $ za 1 000 podnetov"
    within(test_case(:parking)) { assert_text "2 000 + 200 tokenov · 0,0045 $" }
    assert_text "Nepublikované zmeny"
    assert_button "Spustiť všetky testy"
    assert_no_selector ".spinner"
    assert_equal [ written("edited\nprompt") ] * 2, request_bodies.map { it.dig("system_instruction", "parts", 0, "text") }
    assert_draft_saved

    refresh

    assert_field "Úvod", with: "edited\nprompt"
    assert_select "Model", selected: "gemini-2.5-pro · 1,25 $ / 10,00 $ za 1M tokenov"
  end

  test "admin discards the changes of the draft, the discarded draft goes to the history" do
    login_as(@admin)
    visit_playground

    assert_button "Zahodiť zmeny", disabled: true
    fill_in "Úvod", with: "edited prompt"
    click_on "Zahodiť zmeny"

    within("dialog[open]") do
      assert_text "Zahodiť nepublikované zmeny?"
      click_on "Zrušiť"
    end

    assert_no_selector "dialog[open]"
    assert_field "Úvod", with: "edited prompt"

    click_on "Zahodiť zmeny"
    within("dialog[open]") { click_on "Zahodiť zmeny" }

    assert_text "Koncept je rovnaký ako publikovaná verzia. Zahodený koncept je v histórii."
    assert_field "Úvod", with: "checks prompt\n\n---"
    assert_text "Rovnaký ako publikovaná verzia"
    assert_button "Zahodiť zmeny", disabled: true
    assert_equal [ written("edited prompt"), "discard", @admin ], Ai::PromptVersion.last.then { [ it.content, it.cause, it.author ] }
    assert_equal @live, ai_prompts(:generatechecks).reload.draft.content

    click_on "História"
    within(history_dialog) { within(first("li.version-item")) { assert_text "pred zahodením zmien · Jozef Mokry" } }
  end

  test "admin runs at most three single test cases at a time, the others wait" do
    2.times do |index|
      Ai::PromptTestCases::GenerateChecks.create!(prompt: ai_prompts(:generatechecks), name: "Ďalší prípad #{index}", title: "Auto", description: "Auto na chodníku.")
    end
    running = 0
    most_running = 0
    lock = Mutex.new
    stub_request(:post, %r{/models/gemini-2\.5-flash:generateContent})
      .with {
        lock.synchronize { most_running = [ most_running, running += 1 ].max }
        sleep 1
        lock.synchronize { running -= 1 }
      }
      .to_return(body: file_fixture("webmock/gemini/checks-parking.json").read, headers: { "Content-Type" => "application/json" })
    login_as(@admin)
    visit_playground

    all("article.test-case").each { |test_case| test_case.click_on "Spustiť" }

    assert_selector ".result-running", count: 3
    assert_selector ".result-waiting", count: 1, text: "Čaká, kým dobehnú spustené testy…"

    assert_selector "[data-status]", count: 4
    assert_no_selector ".result-waiting"
    assert_equal 3, most_running
  end

  test "admin sees the diff from the published prompt only after opening it" do
    login_as(@admin)
    visit_playground

    edit_check("Vrak") { fill_in "Názov kontroly", with: "Autovrak" }

    assert_no_selector ".diff-line"

    click_on "Nepublikované zmeny"

    within("dialog[open]") do
      assert_selector ".diff-del", text: "- Title: Vrak"
      assert_selector ".diff-add", text: "+ Title: Autovrak"
      click_on "Zavrieť"
    end
    assert_no_selector "dialog[open]"
  end

  test "admin names a version of the draft and restores it after trying another prompt" do
    login_as(@admin)
    visit_playground

    assert_text "Rovnaký ako publikovaná verzia"
    fill_in "Úvod", with: "prompt v1"
    save_version("pred úpravou vraku")

    assert_text "Verzia „pred úpravou vraku“ je v histórii."
    assert_equal [ written("prompt v1"), "named", "pred úpravou vraku", @admin ], Ai::PromptVersion.last.then { [ it.content, it.kind, it.name, it.author ] }

    fill_in "Úvod", with: "prompt v2"
    assert_draft_saved
    click_on "História"

    within(history_dialog) do
      within("li.version-item .version[aria-current=true]") { assert_text "pred úpravou vraku" }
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
    assert_field "Úvod", with: "prompt v1"
    assert_equal [ written("prompt v2"), "restore", @admin ], Ai::PromptVersion.last.then { [ it.content, it.cause, it.author ] }
    assert_equal written("prompt v1"), ai_prompts(:generatechecks).reload.draft.content

    click_on "História"
    within(history_dialog) do
      within("li.version-item .version[aria-current=true]") { assert_text "pred obnovením · Jozef Mokry" }
      assert_text "čo by zmenilo obnovenie"
    end
    select_version("pred úpravou vraku")
    within(history_dialog) do
      assert_text "Koncept je rovnaký ako táto verzia."
      assert_button "Obnoviť do konceptu", disabled: true
    end
  end

  test "admin sees the changes another admin makes in the draft and a version they publish" do
    login_as(@admin)
    visit_playground
    prompt = ai_prompts(:generatechecks)

    prompt.draft.save_typed!(written("their prompt"), by: users(:two), lock_version: 0)
    poll_draft

    assert_field "Úvod", with: "their prompt"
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
    ai_prompts(:generatechecks).draft.save_typed!(written("their prompt"), by: users(:two), lock_version: 0)

    fill_in "Úvod", with: "my prompt"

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
    assert_equal written("my prompt"), ai_prompts(:generatechecks).reload.draft.content
    assert_equal [ written("their prompt"), "conflict", users(:two) ], Ai::PromptVersion.last.then { [ it.content, it.cause, it.author ] }
    click_on "História"
    within(history_dialog) { within(first("li.version-item")) { assert_text "prepísaná pri súbehu · Brian Queen" } }
  end

  test "admin takes the draft another admin saved meanwhile, their own edit goes to the history" do
    login_as(@admin)
    visit_playground
    ai_prompts(:generatechecks).draft.save_typed!(written("their prompt"), by: users(:two), lock_version: 0)

    fill_in "Úvod", with: "my prompt"
    within(".conflict") { click_on "Prevziať uložený koncept" }

    assert_no_selector ".conflict"
    assert_field "Úvod", with: "their prompt"
    assert_selector ".save-state", text: "Koncept naposledy upravil(a) Brian Queen"
    assert_equal written("their prompt"), ai_prompts(:generatechecks).reload.draft.content
    assert_equal [ written("my prompt"), "conflict", @admin ], Ai::PromptVersion.last.then { [ it.content, it.cause, it.author ] }
  end

  test "admin copies the edited prompt" do
    login_as(@admin)
    visit_playground
    # headless Chrome has no clipboard access, record what the page writes to it
    execute_script "navigator.clipboard.writeText = async (text) => { window.copiedText = text }"

    fill_in "Úvod", with: "edited prompt\n{{ CATEGORIES_TABLE }}"
    click_on "Kopírovať"

    assert_button "✔ Skopírované"
    assert_equal written("edited prompt\n{{ CATEGORIES_TABLE }}"), evaluate_script("window.copiedText")
    assert_button "Kopírovať"
  end

  test "admin adds, edits and deletes a checks test case" do
    login_as(@admin)
    visit_playground

    assert_selector ".test-cases-title .count", text: "2"

    click_on "Pridať testovací prípad"
    within("dialog[open]") do
      assert_selector "h2", text: "Nový testovací prípad"
      click_on "Uložiť"

      assert_text "Názov testovacieho prípadu je povinná položka"

      fill_in "Názov testovacieho prípadu", with: "Vrak pri garážach"
      fill_in "Názov podnetu", with: "Opustené auto"
      fill_in "Popis podnetu", with: "Pri garážach stojí vrak bez ŠPZ."
      fill_in "Adresa", with: "Trenčín, Hviezdoslavova 5"
      assert_text "Žiadna: podnet prejde bez kontroly."
      pick_expected_check "Vrak", search: "vr"
      pick_expected_check "Parkovanie", search: "park"
      click_on "Uložiť"
    end

    assert_no_selector "dialog[open]"
    assert_selector "article h3", text: "Vrak pri garážach"
    assert_selector ".test-cases-title .count", text: "3"
    test_case = Ai::PromptTestCase.find_by!(name: "Vrak pri garážach")
    assert_equal({ "title" => "Opustené auto", "description" => "Pri garážach stojí vrak bez ŠPZ.", "address" => "Trenčín, Hviezdoslavova 5" }, test_case.input)
    assert_equal [ "Vrak", "Parkovanie" ], test_case.expected
    within(test_case(test_case)) { assert_equal [ "Vrak", "Parkovanie" ], all(".expected-check").map(&:text) }

    within(test_case(:parking)) { click_on "Upraviť" }
    within("dialog[open]") do
      assert_selector "h2", text: "Upraviť: #{ai_prompt_test_cases(:parking).name}"
      assert_expected_pills "Parkovanie"
      click_on "Zrušiť"
    end

    within(test_case(test_case)) { click_on "Upraviť" }
    within("dialog[open]") do
      assert_selector "h2", text: "Upraviť: Vrak pri garážach"
      assert_expected_pills "Vrak", "Parkovanie"
      find(".check-pill", text: "Vrak").click
      assert_expected_pills "Parkovanie"
      click_on "Uložiť"
    end

    assert_no_selector "dialog[open]"
    within(test_case(test_case)) { assert_selector ".expected-check", exact_text: "Parkovanie" }
    assert_equal [ "Parkovanie" ], test_case.reload.expected

    within(test_case(test_case)) { click_on "Upraviť" }
    within("dialog[open]") do
      find(".check-pill", text: "Parkovanie").click
      assert_text "Žiadna: podnet prejde bez kontroly."
      click_on "Uložiť"
    end
    assert_no_selector "dialog[open]"
    within(test_case(test_case)) { assert_selector "dd", exact_text: "žiadna, podnet prejde" }
    assert_empty test_case.reload.expected

    within(test_case(test_case)) { click_on "Zmazať" }
    within("dialog[open]") do
      assert_text "Naozaj zmazať testovací prípad Vrak pri garážach?"
      click_on "Zrušiť"
    end
    assert_selector "article h3", text: "Vrak pri garážach"

    within(test_case(test_case)) { click_on "Zmazať" }
    within("dialog[open]") { click_on "Zmazať" }

    assert_no_selector "article h3", text: "Vrak pri garážach"
    assert_selector ".test-cases-title .count", text: "2"
    assert_not Ai::PromptTestCase.exists?(test_case.id)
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

    assert_field "Úvod", with: "checks prompt\n\n---"
    fill_in "Úvod", with: "edited checks prompt\n\n---"
    edit_check("Parkovanie") { fill_in "Názov kontroly", with: "Zlé parkovanie" }
    click_on "Publikovať…"
    within("dialog[open]") do
      assert_selector ".diff-del", text: "- checks prompt"
      assert_selector ".diff-add", text: "+ edited checks prompt"
      assert_selector ".diff-del", text: "- Title: Parkovanie"
      assert_selector ".diff-add", text: "+ Title: Zlé parkovanie"
      fill_in "Čo sa zmenilo (nepovinné)", with: "premenované parkovanie"
      click_on "Publikovať"
    end

    assert_text "Koncept je publikovaný, produkcia ho posiela od teraz."
    assert_field "Úvod", with: "edited checks prompt\n\n---"
    assert_check "Zlé parkovanie", "back"
    assert_no_text "Nepublikované zmeny"
    assert_text "Publikovaná verzia: #{I18n.l(Time.current, format: "%-d. %-m. %Y")}"
    assert_text "Jozef Mokry · premenované parkovanie"
    assert_text "Rovnaký ako publikovaná verzia"
    click_on "História"
    within(first("#prompt_versions li.version-item")) do
      assert_text "Publikovaná"
      assert_text "pri publikovaní · Jozef Mokry"
    end
    assert_equal written("edited checks prompt\n\n---").sub("Title: Parkovanie", "Title: Zlé parkovanie"), Ai::Prompt.raw("generatechecks")
  end

  test "admin edits, adds and removes checks in the text of the prompt and the tests run with them" do
    request_bodies = []
    stub_request(:post, %r{/models/gemini-2\.5-flash:generateContent})
      .with { request_bodies << JSON.parse(it.body) }
      .to_return(body: file_fixture("webmock/gemini/checks-parking.json").read, headers: { "Content-Type" => "application/json" })
    login_as(@admin)
    visit_playground

    assert_selector ".view-switch button:first-child[aria-pressed=true]", text: "Kontroly"
    assert_no_field "Prompt"
    assert_selector ".checks-header .count", text: "2"
    assert_check "Parkovanie", "back"
    assert_check "Vrak", "confirm"

    within(check_row("Vrak")) { click_on "Upraviť" }
    within("dialog[open]") do
      assert_selector "h2", text: "Upraviť kontrolu: Vrak"
      fill_in "Názov kontroly", with: "Autovrak"
      click_on "Zrušiť"
    end
    assert_check "Vrak", "confirm"

    # saved as it was, the check keeps its lines in the text as they are
    edit_check("Vrak") { assert_field "Info pre občana", with: "Odstránenie vraku môže trvať dlhšie." }
    assert_no_text "Nepublikované zmeny"

    edit_check("Vrak") do
      fill_in "Pravidlá", with: "Podnet nahlasuje vrak vozidla.\nAj bez evidenčného čísla."
      select "back: občan musí podnet upraviť", from: "Akcia"
    end
    assert_check "Vrak", "back"
    within(check_row("Vrak")) { assert_text "Podnet nahlasuje vrak vozidla. · Aj bez evidenčného čísla." }
    assert_text "Nepublikované zmeny"

    click_on "Pridať kontrolu"
    within("dialog[open]") do
      assert_selector "h2", text: "Nová kontrola"
      assert_select "Akcia", selected: "confirm: občan potvrdí a pokračuje"
      assert_checked_field "Aktívna"
      click_on "Uložiť"

      # the title is required
      fill_in "Názov kontroly", with: "Rozkopávka"
      fill_in "Info pre občana", with: "Rozkopávky povoľuje obec."
      fill_in "Pravidlá", with: "Podnet sa týka rozkopanej cesty."
      click_on "Uložiť"
    end
    assert_no_selector "dialog[open]"
    assert_selector ".checks-header .count", text: "3"
    assert_check "Rozkopávka", "confirm"

    vrak = "Title: Vrak\n\nEnabled: true\n\nInfo:\n```\nOdstránenie vraku môže trvať dlhšie.\n```\n\nAction: back\n\nRules:\n" \
           "- Podnet nahlasuje vrak vozidla.\n- Aj bez evidenčného čísla.\n"
    edited = written.sub(/Title: Vrak.*\z/m, "#{vrak}\n---\n\n" \
                         "Title: Rozkopávka\n\nEnabled: true\n\nInfo:\n```\nRozkopávky povoľuje obec.\n```\n\nAction: confirm\n\nRules:\n- Podnet sa týka rozkopanej cesty.\n")
    within(test_case(:parking)) do
      click_on "Spustiť"
      assert_text "✔ Prešiel"
    end
    assert_equal edited, request_bodies.last.dig("system_instruction", "parts", 0, "text")

    # the text is only to read, it is edited in the checks view
    click_on "Text"
    assert_field "Prompt", with: edited, readonly: true
    assert_no_field "Úvod"
    assert_draft_saved

    refresh

    assert_field "Prompt", with: edited, readonly: true
    click_on "Kontroly", exact: true
    assert_selector ".checks-header .count", text: "3"
    assert_check "Vrak", "back"

    within(check_row("Rozkopávka")) { click_on "Odstrániť" }
    within("dialog[open]") do
      assert_text "Naozaj odstrániť kontrolu Rozkopávka?"
      click_on "Zmazať"
    end

    assert_selector ".checks-header .count", text: "2"
    assert_no_selector ".check-title", text: "Rozkopávka"
    within(check_row("Parkovanie")) { click_on "Odstrániť" }
    within("dialog[open]") { click_on "Zmazať" }
    click_on "Text"
    assert_field "Prompt", with: "checks prompt\n\n---\n## Checks dictionary\n\n#{vrak}"
  end

  test "admin picks the expected checks of a test case from the draft, a check just added included" do
    login_as(@admin)
    visit_playground

    click_on "Pridať kontrolu"
    within("dialog[open]") do
      fill_in "Názov kontroly", with: "Čistenie potoka"
      click_on "Uložiť"
    end
    assert_check "Čistenie potoka", "confirm"

    click_on "Pridať testovací prípad"
    within("dialog[open]") do
      fill_in "Názov testovacieho prípadu", with: "Potok plný odpadkov"
      fill_in "Názov podnetu", with: "Znečistený potok"
      fill_in "Popis podnetu", with: "V potoku sú pneumatiky a vrecia s odpadom."

      fill_in "Očakávané kontroly", with: "xyz"
      assert_text "„xyz“ v koncepte nie je. Pridajte ju vľavo."

      # without the diacritics, picked with the keyboard
      fill_in "Očakávané kontroly", with: "cist"
      assert_selector "#expected_options [role=option]", count: 1
      find_field("Očakávané kontroly").send_keys(:down, :enter)
      assert_expected_pills "Čistenie potoka"

      # Escape closes the list, not the modal; Backspace in the empty search removes the last check
      find_field("Očakávané kontroly").send_keys(:escape)
      assert_no_selector "#expected_options:popover-open"
      find_field("Očakávané kontroly").send_keys(:backspace)
      assert_expected_pills

      pick_expected_check "Čistenie potoka", search: "potok"
      click_on "Uložiť"
    end

    assert_no_selector "dialog[open]"
    assert_equal [ "Čistenie potoka" ], Ai::PromptTestCase.find_by!(name: "Potok plný odpadkov").expected
  end

  test "admin sees the checks the test cases expect that are not in the draft and renames a check in the test cases too" do
    login_as(@admin)
    visit_playground

    within(check_row("Parkovanie")) { assert_selector ".usage-pill", text: "1 testovací prípad" }
    within(check_row("Vrak")) { assert_no_selector ".usage-pill" }

    edit_check("Parkovanie") do
      fill_in "Názov kontroly", with: "Zlé parkovanie"
      uncheck "Premenovať aj v 1 testovacom prípade"
    end

    within(test_case(:parking)) do
      assert_selector ".expected-check.missing", text: "Parkovanie"
      assert_text "„Parkovanie“ v koncepte nie je, test neprejde."
    end
    within(check_row("Zlé parkovanie")) { assert_no_selector ".usage-pill" }

    click_on "Publikovať…"
    within("dialog[open]") do
      assert_text "Testovacie prípady očakávajú kontroly, ktoré v koncepte nie sú. Publikovať sa dá, ale tieto testy neprejdú:"
      assert_text "„Parkovanie“: Zle zaparkované auto"
      click_on "Zrušiť"
    end

    within(test_case(:parking)) { click_on "Upraviť" }
    within("dialog[open]") do
      assert_selector ".check-pill.missing", text: "Parkovanie"
      assert_text "„Parkovanie“ v koncepte nie je."
      click_on "Zrušiť"
    end

    # back to the title the case expects, nothing to rename in it
    edit_check("Zlé parkovanie") do
      fill_in "Názov kontroly", with: "Parkovanie"
      assert_no_text "Premenovať aj"
    end
    within(test_case(:parking)) { assert_no_selector ".expected-check.missing" }

    edit_check("Parkovanie") do
      fill_in "Názov kontroly", with: "Nesprávne parkovanie"
      assert_checked_field "Premenovať aj v 1 testovacom prípade"
    end

    within(test_case(:parking)) { assert_selector ".expected-check", exact_text: "Nesprávne parkovanie" }
    within(test_case(:parking)) { assert_no_selector ".expected-check.missing" }
    within(check_row("Nesprávne parkovanie")) { assert_selector ".usage-pill", text: "1 testovací prípad" }
    assert_equal [ "Nesprávne parkovanie" ], ai_prompt_test_cases(:parking).reload.expected

    within(check_row("Nesprávne parkovanie")) { click_on "Odstrániť" }
    within("dialog[open]") do
      assert_text "Naozaj odstrániť kontrolu Nesprávne parkovanie? Očakáva ju 1 testovací prípad, ostane v ňom červená."
      click_on "Zmazať"
    end
    within(test_case(:parking)) { assert_selector ".expected-check.missing", text: "Nesprávne parkovanie" }
    assert_draft_saved
  end

  test "admin disables a check, the tests run without it and the cases expecting it are marked, then enables it again" do
    request_bodies = []
    stub_request(:post, %r{/models/gemini-2\.5-flash:generateContent})
      .with { request_bodies << JSON.parse(it.body) }
      .to_return(body: file_fixture("webmock/gemini/checks-parking.json").read, headers: { "Content-Type" => "application/json" })
    login_as(@admin)
    visit_playground

    within(check_row("Parkovanie")) { assert_no_selector ".check-disabled" }
    edit_check("Parkovanie") { uncheck "Aktívna" }
    within(check_row("Parkovanie")) { assert_selector ".check-disabled", text: "vypnutá" }
    assert_selector ".checks-header .count", text: "2 · 1 vypnutá"
    assert_text "Nepublikované zmeny"

    within(test_case(:parking)) do
      assert_selector ".expected-check.missing.disabled", text: "Parkovanie"
      assert_text "„Parkovanie“ je v koncepte vypnutá, test neprejde."
      click_on "Spustiť"
      assert_text "Vrátené kontroly: Parkovanie"
    end
    # the model gets the prompt without the disabled check (the stub answers the same anyway)
    assert_equal written.sub(/Title: Parkovanie.*?---\n\n/m, ""), request_bodies.last.dig("system_instruction", "parts", 0, "text")

    within(test_case(:parking)) { click_on "Upraviť" }
    within("dialog[open]") do
      assert_selector ".check-pill.missing.disabled", text: "Parkovanie"
      assert_text "„Parkovanie“ je v koncepte vypnutá, test neprejde."
      click_on "Zrušiť"
    end

    click_on "Publikovať…"
    within("dialog[open]") do
      assert_text "Testovacie prípady očakávajú kontroly, ktoré sú v koncepte vypnuté. Publikovať sa dá, ale tieto testy neprejdú:"
      assert_text "„Parkovanie“ (vypnutá): Zle zaparkované auto"
      click_on "Zrušiť"
    end

    # editing it keeps it disabled
    edit_check("Parkovanie") do
      assert_unchecked_field "Aktívna"
      fill_in "Pravidlá", with: "Podnet nahlasuje zle zaparkované auto."
    end
    within(check_row("Parkovanie")) { assert_selector ".check-disabled" }
    click_on "Text"
    assert_includes find_field("Prompt").value, "Title: Parkovanie\n\nEnabled: false\n\nInfo:"
    click_on "Kontroly", exact: true

    edit_check("Parkovanie") { check "Aktívna" }
    within(check_row("Parkovanie")) { assert_no_selector ".check-disabled" }
    assert_selector ".checks-header .count", exact_text: "2"
    within(test_case(:parking)) { assert_no_selector ".expected-check.missing" }
    click_on "Text"
    assert_includes find_field("Prompt").value, "Title: Parkovanie\n\nEnabled: true\n\nInfo:"
    assert_draft_saved
  end

  test "a disabled check keeps its lines in the text, only its Enabled line changes" do
    login_as(@admin)
    visit_playground

    edit_check("Vrak") { uncheck "Aktívna" }
    click_on "Text"
    assert_field "Prompt", with: written.sub("Title: Vrak\n\nEnabled: true", "Title: Vrak\n\nEnabled: false")
    click_on "Kontroly", exact: true

    edit_check("Vrak") { check "Aktívna" }
    assert_no_text "Nepublikované zmeny"
    assert_text "Rovnaký ako publikovaná verzia"
  end

  test "admin goes back to the checks of a version in the history" do
    login_as(@admin)
    visit_playground

    edit_check("Vrak") { fill_in "Názov kontroly", with: "Autovrak" }
    save_version("autovrak")
    assert_includes Ai::PromptVersion.last.content, "Title: Autovrak"

    within(check_row("Parkovanie")) { click_on "Odstrániť" }
    within("dialog[open]") { click_on "Zmazať" }
    click_on "História"
    within(history_dialog) do
      within("li.version-item .version[aria-current=true]") { assert_text "autovrak" }
      assert_selector ".diff-add", text: "+ Title: Parkovanie"
      click_on "Obnoviť do konceptu"
    end

    assert_text "Koncept je teraz verzia"
    assert_selector ".checks-header .count", text: "2"
    assert_check "Parkovanie", "back"
    assert_check "Autovrak", "confirm"
  end

  test "a version the admin restores gets the --- lines between its checks, the blank lines between their fields and their Enabled lines" do
    ai_prompts(:generatechecks).versions.create!(content: unwritten(@live.sub("checks prompt", "older prompt")), kind: "named",
                                                 name: "bez oddeľovačov")
    login_as(@admin)
    visit_playground

    assert_no_text "Nepublikované zmeny"

    click_on "História"
    select_version("bez oddeľovačov")
    within(history_dialog) { click_on "Obnoviť do konceptu" }

    assert_field "Úvod", with: "older prompt\n\n---"
    click_on "Nepublikované zmeny"
    within("dialog[open]") do
      # written as the published version is, so only the intro differs from it
      assert_selector ".diff .diff-add", count: 1
      assert_selector ".diff-add", text: "+ older prompt"
      click_on "Zavrieť"
    end
    click_on "Text"
    assert_field "Prompt", with: written("older prompt\n\n---")

    click_on "Zahodiť zmeny"
    within("dialog[open]") { click_on "Zahodiť zmeny" }

    assert_field "Prompt", with: @live
    assert_no_text "Nepublikované zmeny"
  end

  test "the checks view writes a published version written otherwise apart, as a change of the draft" do
    login_as(@admin)
    publish_checks_prompt(unwritten(@live))
    visit_playground

    assert_text "Nepublikované zmeny"
    assert_draft_saved
    assert_equal @live, ai_prompts(:generatechecks).reload.draft.content
    click_on "Markdown"
    within(".markdown-view") { assert_selector "p", exact_text: "Action: confirm" }
  end

  test "admin links a check to a CMS page, opens it to see it is the right one, and sees the links the CMS has no page for" do
    parking = "/podnet-tykajuci-sa-nespravneho-parkovania"
    login_as(@admin)
    # Parkovanie links a page not about a kind of issue, Vrak a page the CMS no longer has
    publish_checks_prompt(@live.sub("More Info: #{parking}", "More Info: /kontakt")
                               .sub("Action: confirm", "More Info: /podnet-tykajuci-sa-vraku\n\nAction: confirm"))
    visit_playground

    within(check_row("Parkovanie")) do
      assert_link "/kontakt", href: "/kontakt"
      assert_no_text "stránka sa v CMS nenašla"
    end
    # found, any page of the CMS can be picked
    within(check_row("Parkovanie")) { click_on "Upraviť" }
    within("dialog[open]") do
      assert_field "Viac info", with: "Kontakt (/kontakt)"
      assert_no_text "Stránka sa v CMS nenašla"
      click_on "Zrušiť"
    end

    within(check_row("Vrak")) do
      assert_link "/podnet-tykajuci-sa-vraku"
      assert_text "stránka sa v CMS nenašla"
    end
    assert_selector ".flash", text: "Niektoré kontroly odkazujú na stránku, ktorá sa v CMS nenašla. Sú označené v zozname kontrol."
    assert_no_selector ".problems li"

    within(check_row("Vrak")) { click_on "Upraviť" }
    within("dialog[open]") do
      assert_field "Viac info", with: "/podnet-tykajuci-sa-vraku (stránka sa nenašla)"
      assert_text "Stránka sa v CMS nenašla, možno sa zmenila jej adresa."

      # the published pages of the CMS root category, the link the CMS has no page for kept
      find_field("Viac info").click
      assert_equal [ "bez odkazu", "stránka sa nenašla /podnet-tykajuci-sa-vraku", "Kontakt /kontakt",
                     "Podnet týkajúci sa nesprávneho parkovania #{parking}" ],
                   all("#page_options [role=option]").map { it.text.squish }
      # a search by title, without diacritics; Escape closes the list, the modal and the page stay
      fill_in "Viac info", with: "nespravne"
      assert_selector "#page_options [role=option]", count: 1
      find_field("Viac info").send_keys(:escape)
      assert_no_selector "#page_options:popover-open"
      assert_field "Viac info", with: "/podnet-tykajuci-sa-vraku (stránka sa nenašla)"

      fill_in "Viac info", with: "parkovania"
      find_field("Viac info").send_keys(:enter)
      assert_field "Viac info", with: "Podnet týkajúci sa nesprávneho parkovania (#{parking})"
      assert_no_text "Stránka sa v CMS nenašla"
      cms_page = window_opened_by { click_on "Otvoriť stránku" }
      within_window(cms_page) { assert_text "Nesprávne parkovanie nahláste obecnej polícii." }
      cms_page.close
      click_on "Uložiť"
    end

    within(check_row("Vrak")) { assert_link parking }
    assert_no_text "Niektoré kontroly odkazujú na stránku"
    assert_draft_saved
    content = ai_prompts(:generatechecks).reload.draft.content
    assert_equal [ "More Info: /kontakt", "More Info: #{parking}" ], content.lines(chomp: true).grep(/^More Info:/)
    assert_includes content, "Title: Vrak\n\nEnabled: true\n\nInfo:\n```\nOdstránenie vraku môže trvať dlhšie.\n```\n\nMore Info: #{parking}\n\nAction: confirm"
  end

  test "admin sees what the wizard would not handle and that a text the checks view does not understand cannot be edited" do
    login_as(@admin)
    publish_checks_prompt(@live.sub("Action: confirm", "Action: maybe"))
    visit_playground

    assert_check "Vrak", "maybe"
    assert_text "Kontrola „Vrak“ nemá akciu back ani confirm."
    click_on "Publikovať…"
    within("dialog[open]") do
      assert_text "Kontrola „Vrak“ nemá akciu back ani confirm."
      click_on "Zrušiť"
    end

    publish_checks_prompt(@live.sub("Rules:\n- Podnet nahlasuje vrak", "Severity: high\nRules:\n- Podnet nahlasuje vrak"))
    visit_playground

    assert_text "Editor kontrol nerozumie riadku 32 v texte: „Severity: high“. Obnovte inú verziu z histórie alebo zahoďte zmeny."
    assert_no_field "Úvod"
    assert_no_button "Pridať kontrolu"

    publish_checks_prompt("checks prompt without the dictionary")
    visit_playground

    assert_text "Prompt nemá nadpis „## Checks dictionary“, pod ktorým sú kontroly. Obnovte inú verziu z histórie alebo zahoďte zmeny."
    # without the checks of the draft, no expected check is marked missing
    within(test_case(:parking)) { assert_no_selector ".expected-check.missing" }
  end

  test "admin reads the checks prompt rendered as markdown, its HTML as text" do
    login_as(@admin)
    visit_playground

    fill_in "Úvod", with: "# Kontroly\n\nPozor na <b>tučné</b>.\n\n---"
    click_on "Markdown"

    within(".markdown-view") do
      assert_selector "h1", text: "Kontroly"
      assert_text "Pozor na <b>tučné</b>."
      assert_no_selector "b"
      assert_selector "hr", count: 2
      assert_selector "h2", text: "Checks dictionary"
      assert_selector "pre code", text: "Nesprávne parkovanie nahláste priamo obecnej polícii."
      # the view wrote the fields of the checks apart, so markdown does not join them into one paragraph
      assert_selector "p", exact_text: "More Info: /podnet-tykajuci-sa-nespravneho-parkovania"
      assert_selector "p", exact_text: "Action: back"
      assert_selector "li", text: "Podnet nahlasuje vrak vozidla."
    end
    assert_no_field "Prompt"
    assert_no_field "Úvod"
    assert_draft_saved

    refresh

    assert_selector ".markdown-view h1", text: "Kontroly"
    click_on "Text"
    assert_no_selector ".markdown-view"
    assert_field "Prompt", readonly: true
  end

  test "admin edits another prompt in its text and reads it rendered as markdown, without the checks view" do
    login_as(@admin)
    visit_playground("moderatecomments")

    assert_selector ".view-switch button[aria-pressed=true]", text: "Text"
    assert_no_button "Kontroly", exact: true
    fill_in "Prompt", with: "## Pravidlá\n\n- slušne\n- k veci"
    click_on "Markdown"

    within(".markdown-view") do
      assert_selector "h2", text: "Pravidlá"
      assert_selector "li", count: 2
    end
    assert_no_field "Prompt"
    assert_draft_saved

    click_on "Text"
    assert_no_selector ".markdown-view"
    assert_field "Prompt", with: "## Pravidlá\n\n- slušne\n- k veci", readonly: false
  end

  test "admin's publish is refused when another version was published since the page was loaded" do
    login_as(@admin)
    visit_playground
    fill_in "Úvod", with: "my prompt"
    assert_draft_saved
    prompt = ai_prompts(:generatechecks)
    # another admin published the draft as it was before this admin's edit
    prompt.publications.create!(version: prompt.versions.create!(content: "other admin's prompt", kind: "published"), published_by: users(:two))

    click_on "Publikovať…"
    within("dialog[open]") { click_on "Publikovať" }

    assert_text "Koncept nie je publikovaný: medzitým niekto publikoval inú verziu."
    assert_field "Úvod", with: "my prompt"
    click_on "Nepublikované zmeny"
    within("dialog[open]") do
      assert_selector ".diff-del", text: "- other admin's prompt"
      assert_selector ".diff-add", text: "+ my prompt"
    end
    assert_equal "other admin's prompt", Ai::Prompt.raw("generatechecks")
  end

  test "admin switches between the prompts, each with its own test cases, the suggestions prompt has none" do
    login_as(@admin)
    visit_playground

    assert_selector "article h3", text: ai_prompt_test_cases(:parking).name
    assert_no_selector "article h3", text: ai_prompt_test_cases(:insult).name

    within(".prompt-tabs") { click_on "Moderovanie komentárov" }

    assert_selector "h1", text: "Testovanie promptu: Moderovanie komentárov (moderatecomments)"
    assert_field "Prompt", with: ai_prompt_versions(:moderatecomments_live).content
    assert_selector "article h3", text: ai_prompt_test_cases(:insult).name
    assert_no_selector "article h3", text: ai_prompt_test_cases(:parking).name

    within(".prompt-tabs") { click_on "Návrhy podnetu z fotiek" }

    assert_selector "h1", text: "Testovanie promptu: Návrhy podnetu z fotiek (generatesuggestions)"
    assert_text "Testovacie prípady pre tento prompt zatiaľ nie sú podporované."
    assert_no_link "Pridať testovací prípad"
    assert_no_button "Spustiť všetky testy"
    fill_in "Prompt", with: "Navrhni kategórie."
    assert_draft_saved
    assert_equal "Navrhni kategórie.", ai_prompts(:generatesuggestions).reload.draft.content
  end

  test "admin adds a moderation test case for a comment that is ok and runs the moderation cases" do
    stub_request(:post, %r{/models/gemini-2\.5-flash:generateContent})
      .to_return(body: file_fixture("webmock/gemini/moderate-comment-toxic.json").read, headers: { "Content-Type" => "application/json" })
    login_as(@admin)
    visit_playground("moderatecomments")

    click_on "Pridať testovací prípad"
    within("dialog[open]") do
      fill_in "Názov testovacieho prípadu", with: "Poďakovanie"
      fill_in "Text komentára", with: "Ďakujeme za rýchlu opravu."
      choose "Komentár je nevhodný"
      click_on "Uložiť"

      assert_text "Očakávané kritériá musí obsahovať aspoň jedno kritérium"

      choose "Komentár je v poriadku"
      click_on "Uložiť"
    end

    assert_selector "article h3", text: "Poďakovanie"
    test_case = Ai::PromptTestCase.find_by!(name: "Poďakovanie")
    assert_instance_of Ai::PromptTestCases::ModerateComments, test_case
    assert_equal [ { "comment_text" => "Ďakujeme za rýchlu opravu.", "issue_title" => "", "issue_description" => "" }, [] ], [ test_case.input, test_case.expected ]
    within(test_case(test_case)) { assert_selector "dd", text: "v poriadku" }

    click_on "Spustiť všetky testy"

    within(test_case(:insult)) do
      assert_text "✔ Prešiel"
      assert_selector ".flagged", text: "urážlivý: 0,9"
      assert_text "komentár by sa skryl"
    end
    within(test_case(test_case)) { assert_text "✘ Neprešiel" }
    assert_text "Prešlo 1 z 3"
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

  # The model and the view are kept in localStorage, start every test without them
  def visit_playground(prompt_name = "generatechecks")
    visit admin_ai_prompt_path(prompt_name)
    execute_script "localStorage.clear()"
    refresh
  end

  # The published checks prompt with the intro. It is written as the checks view writes it: its checks
  # separated by ---, the fields of each by a blank line, each with an Enabled line.
  def written(intro = "checks prompt\n\n---")
    @live.sub("checks prompt\n\n---", intro)
  end

  # The checks prompt written as before the checks view: no --- between the checks, no blank lines between their fields,
  # no Enabled lines.
  def unwritten(content)
    content.gsub("Enabled: true\n\n", "").gsub(/\n\n(?=(?:Info|More Info|Action|Rules):)/, "\n").sub("\n---\n\nTitle: Vrak", "\nTitle: Vrak")
  end

  def publish_checks_prompt(content)
    prompt = ai_prompts(:generatechecks).reload
    prompt.draft.save_typed!(content, by: users(:two), lock_version: prompt.draft.lock_version)
    prompt.publish!(by: users(:two), published_version_id: prompt.live_version.id, draft_lock_version: prompt.draft.lock_version)
  end

  def check_row(title)
    find(".check-title", exact_text: title).ancestor(".check")
  end

  def assert_check(title, action)
    within(check_row(title)) { assert_selector ".check-action", exact_text: action }
  end

  # Edits the check in the check modal with the block, then saves it.
  def edit_check(title)
    within(check_row(title)) { click_on "Upraviť" }
    within("dialog[open]") do
      yield
      click_on "Uložiť"
    end
    assert_no_selector "dialog[open]"
  end

  # Picks the check in the expected checks of the open test case form.
  def pick_expected_check(title, search:)
    fill_in "Očakávané kontroly", with: search
    find("#expected_options [role=option]", text: title).click
    assert_selector ".check-pill", text: title
  end

  def assert_expected_pills(*titles)
    assert_selector ".check-pill", count: titles.size
    assert_equal titles, all(".check-pill [data-pill-title]").map(&:text)
  end

  def history_dialog
    find("dialog#history_dialog[open]")
  end

  # Selects the newest version with the text in the history dialog.
  def select_version(text)
    within(history_dialog) { find("li.version-item", text:, match: :first).find("button").click }
  end

  def test_case(name_or_record)
    record = name_or_record.is_a?(Symbol) ? ai_prompt_test_cases(name_or_record) : name_or_record
    find("##{ActionView::RecordIdentifier.dom_id(record)}")
  end
end
