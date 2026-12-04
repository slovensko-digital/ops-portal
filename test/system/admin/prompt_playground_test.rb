require "application_system_test_case"

class Admin::PromptPlaygroundTest < ApplicationSystemTestCase
  setup do
    @admin = users(:one)
    @original_admin_emails = ENV["ADMIN_EMAILS"]
    ENV["ADMIN_EMAILS"] = @admin.email

    @live = ai_prompt_snapshots(:generatechecks_live).content

    Rails.cache.delete("gemini/models")
    stub_request(:get, %r{generativelanguage\.googleapis\.com/v1beta/models\?}).to_return(
      body: file_fixture("webmock/gemini/models.json").read,
      headers: { "Content-Type" => "application/json" }
    )
  end

  teardown do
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
    assert_no_text "Líši sa od publikovanej verzie"

    assert_select "Model", selected: "gemini-2.5-flash (produkcia) · 0,30 $ / 2,50 $ za 1M tokenov"

    fill_in "Úvod", with: "edited\nprompt"
    select "gemini-2.5-pro · 1,25 $ / 10,00 $ za 1M tokenov", from: "Model"
    # the job runs while the run is created, the page then gets its results by polling
    perform_enqueued_jobs(only: Ai::RunPromptTestsJob) do
      click_on "Spustiť všetky testy"

      assert_button "Vyhodnocujú sa testy…", disabled: true
      within(test_case(:parking)) { assert_selector ".result-running .spinner" }

      within(test_case(:parking)) { assert_text "✔ Prešiel" }
      within(test_case(:pothole)) do
        assert_text "✘ Neprešiel"
        assert_text "Navyše: Parkovanie"
      end
    end
    assert_equal [ written("edited\nprompt"), "gemini-2.5-pro" ], Ai::PromptTestRun.last.then { [ it.content, it.model ] }
    assert_text "Prešlo 1 z 2 · cena 0,009 $ · ≈ 4,5 $ za 1 000 podnetov"
    within(test_case(:parking)) { assert_text "2 000 + 200 tokenov · 0,0045 $" }
    assert_text "Líši sa od publikovanej verzie"
    assert_button "Spustiť všetky testy"
    assert_no_selector ".spinner"
    assert_equal [ written("edited\nprompt") ] * 2, request_bodies.map { it.dig("system_instruction", "parts", 0, "text") }

    refresh

    assert_field "Úvod", with: "edited\nprompt"
    assert_select "Model", selected: "gemini-2.5-pro · 1,25 $ / 10,00 $ za 1M tokenov"

    click_on "Načítať publikovanú"

    within("dialog[open]") do
      assert_text "Načítať publikovanú verziu?"
      click_on "Zrušiť"
    end

    assert_no_selector "dialog[open]"
    assert_field "Úvod", with: "edited\nprompt"

    click_on "Načítať publikovanú"
    within("dialog[open]") { click_on "Načítať bez snapshotu" }

    assert_no_selector "dialog[open]"
    assert_field "Úvod", with: "checks prompt\n\n---"
    assert_no_text "Líši sa od publikovanej verzie"

    click_on "Načítať publikovanú"

    assert_no_selector "dialog[open]"
  end

  test "admin runs at most three single test cases at a time, the others wait" do
    2.times do |index|
      Ai::PromptTestCases::IssueChecks.create!(name: "Ďalší prípad #{index}", title: "Auto", description: "Auto na chodníku.")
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

    click_on "Rozdiel"

    within("dialog[open]") do
      assert_selector ".diff-del", text: "- Title: Vrak"
      assert_selector ".diff-add", text: "+ Title: Autovrak"
      click_on "Zavrieť"
    end
    assert_no_selector "dialog[open]"
  end

  test "admin saves a snapshot before loading the published prompt" do
    login_as(@admin)
    visit_playground

    fill_in "Úvod", with: "edited prompt"
    click_on "Načítať publikovanú"
    within("dialog[open]") { click_on "Uložiť snapshot a načítať" }

    assert_field "Úvod", with: "checks prompt\n\n---"
    click_on "Snapshoty"
    within("#prompt_snapshots") { assert_text "pred načítaním publikovanej verzie · Jozef Mokry" }
    assert_equal [ written("edited prompt"), "live_reload" ], Ai::PromptSnapshot.last.then { [ it.content, it.reason ] }
  end

  test "admin creates a snapshot and goes back to it after trying another prompt" do
    login_as(@admin)
    visit_playground

    fill_in "Úvod", with: "prompt v1"
    click_on "Snapshoty"
    within(snapshots_dialog) do
      fill_in "Poznámka (nepovinné)", with: "pred úpravou vraku"
      click_on "Vytvoriť snapshot"

      within("#prompt_snapshots") { assert_text "pred úpravou vraku" }
      assert_button "✔ Snapshot uložený"
      assert_field "Poznámka (nepovinné)", with: ""

      click_on "Vytvoriť snapshot"

      assert_button "Rovnaký ako posledný snapshot"
      click_on "Zavrieť"
    end
    assert_equal 1, Ai::PromptSnapshot.where(reason: "manual").count

    fill_in "Úvod", with: "prompt v2"
    click_on "Snapshoty"
    within(first("#prompt_snapshots li")) { click_on "Porovnať / obnoviť" }

    within(snapshot_dialog) do
      assert_text "pred úpravou vraku"
      assert_selector ".diff-del", text: "- prompt v2"
      assert_selector ".diff-add", text: "+ prompt v1"
      assert_text "Aktuálny prompt sa pred obnovením uloží ako snapshot."
      click_on "Obnoviť tento snapshot"
    end

    assert_no_selector "dialog[open]"
    assert_field "Úvod", with: "prompt v1"
    assert_equal [ written("prompt v2"), "revert" ], Ai::PromptSnapshot.last.then { [ it.content, it.reason ] }

    click_on "Snapshoty"
    within("#prompt_snapshots") { assert_text "pred obnovením snapshotu" }
    within(first("#prompt_snapshots li")) { click_on "Porovnať / obnoviť" }

    within(snapshot_dialog) do
      assert_no_text "Aktuálny prompt sa pred obnovením uloží ako snapshot."
      click_on "Zavrieť"
    end
    within(snapshots_dialog) { click_on "Zavrieť" }
    assert_no_selector "dialog[open]"
    assert_field "Úvod", with: "prompt v1"
  end

  test "an edited prompt is saved as a snapshot automatically once" do
    login_as(@admin)
    visit_playground

    auto_snapshot
    assert_equal 0, Ai::PromptSnapshot.where(reason: "auto").count

    fill_in "Úvod", with: "edited prompt"
    auto_snapshot

    click_on "Snapshoty"
    within("#prompt_snapshots") { assert_text "automaticky" }
    assert_equal [ written("edited prompt"), "auto" ], Ai::PromptSnapshot.last.then { [ it.content, it.reason ] }

    auto_snapshot
    sleep 0.5

    assert_equal 1, Ai::PromptSnapshot.where(reason: "auto").count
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
      check "Vrak"
      fill_in "Ďalšie očakávané kontroly", with: "Nová kontrola"
      click_on "Uložiť"
    end

    assert_no_selector "dialog[open]"
    assert_selector "article h3", text: "Vrak pri garážach"
    assert_selector ".test-cases-title .count", text: "3"
    test_case = Ai::PromptTestCase.find_by!(name: "Vrak pri garážach")
    assert_equal({ "title" => "Opustené auto", "description" => "Pri garážach stojí vrak bez ŠPZ.", "address" => "Trenčín, Hviezdoslavova 5" }, test_case.input)
    assert_equal [ "Vrak", "Nová kontrola" ], test_case.expected

    within(test_case(:parking)) { click_on "Upraviť" }
    within("dialog[open]") do
      assert_selector "h2", text: "Upraviť: #{ai_prompt_test_cases(:parking).name}"
      assert_checked_field "Parkovanie"
      click_on "Zrušiť"
    end

    within(test_case(test_case)) { click_on "Upraviť" }
    within("dialog[open]") do
      assert_selector "h2", text: "Upraviť: Vrak pri garážach"
      assert_no_checked_field "Parkovanie"
      assert_checked_field "Nová kontrola"
      uncheck "Vrak"
      click_on "Uložiť"
    end

    assert_no_selector "dialog[open]"
    within(test_case(test_case)) { assert_selector "dd", exact_text: "Nová kontrola" }
    assert_equal [ "Nová kontrola" ], test_case.reload.expected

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

    assert_text "Publikovaná verzia: #{I18n.l(ai_prompt_snapshots(:generatechecks_live).published_at, format: "%-d. %-m. %Y %H:%M")}"
    click_on "Publikovať…"
    within("dialog[open]") do
      assert_text "Prompt je rovnaký ako publikovaná verzia."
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
      # the checks are separated by ---, the one the text did not have is added
      assert_selector ".diff-add", exact_text: "+ ---"
      fill_in "Poznámka (nepovinné)", with: "premenované parkovanie"
      click_on "Publikovať"
    end

    assert_text "Prompt je publikovaný, produkcia ho posiela od teraz."
    assert_field "Úvod", with: "edited checks prompt\n\n---"
    assert_check "Zlé parkovanie", "back"
    assert_no_text "Líši sa od publikovanej verzie"
    assert_text "Publikovaná verzia: #{I18n.l(Time.current, format: "%-d. %-m. %Y")}"
    assert_text "Jozef Mokry · premenované parkovanie"
    click_on "Snapshoty"
    within(first("#prompt_snapshots li")) do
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
    assert_no_text "Líši sa od publikovanej verzie"

    edit_check("Vrak") do
      fill_in "Pravidlá", with: "Podnet nahlasuje vrak vozidla.\nAj bez evidenčného čísla."
      select "back: občan musí podnet upraviť", from: "Akcia"
    end
    assert_check "Vrak", "back"
    within(check_row("Vrak")) { assert_text "Podnet nahlasuje vrak vozidla. · Aj bez evidenčného čísla." }
    assert_text "Líši sa od publikovanej verzie"

    click_on "Pridať kontrolu"
    within("dialog[open]") do
      assert_selector "h2", text: "Nová kontrola"
      assert_select "Akcia", selected: "confirm: občan potvrdí a pokračuje"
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

    vrak = "Title: Vrak\nInfo:\n```\nOdstránenie vraku môže trvať dlhšie.\n```\nAction: back\nRules:\n" \
           "- Podnet nahlasuje vrak vozidla.\n- Aj bez evidenčného čísla.\n"
    edited = written.sub(/Title: Vrak.*\z/m, "#{vrak}\n---\n\n" \
                         "Title: Rozkopávka\nInfo:\n```\nRozkopávky povoľuje obec.\n```\nAction: confirm\nRules:\n- Podnet sa týka rozkopanej cesty.\n")
    within(test_case(:parking)) do
      click_on "Spustiť"
      assert_text "✔ Prešiel"
    end
    assert_equal edited, request_bodies.last.dig("system_instruction", "parts", 0, "text")

    # the text is only to read, it is edited in the checks view
    click_on "Text"
    assert_field "Prompt", with: edited, readonly: true
    assert_no_field "Úvod"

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

  test "admin goes back to the checks of a snapshot" do
    login_as(@admin)
    visit_playground

    edit_check("Vrak") { fill_in "Názov kontroly", with: "Autovrak" }
    click_on "Snapshoty"
    within(snapshots_dialog) do
      click_on "Vytvoriť snapshot"
      within("#prompt_snapshots") { assert_text "ručne · Jozef Mokry" }
      click_on "Zavrieť"
    end
    assert_includes Ai::PromptSnapshot.last.content, "Title: Autovrak"

    within(check_row("Parkovanie")) { click_on "Odstrániť" }
    within("dialog[open]") { click_on "Zmazať" }
    click_on "Snapshoty"
    within(first("#prompt_snapshots li")) { click_on "Porovnať / obnoviť" }
    within(snapshot_dialog) do
      assert_selector ".diff-add", text: "+ Title: Parkovanie"
      click_on "Obnoviť tento snapshot"
    end

    assert_no_selector "dialog[open]"
    assert_selector ".checks-header .count", text: "2"
    assert_check "Parkovanie", "back"
    assert_check "Autovrak", "confirm"
  end

  test "a snapshot the admin goes back to gets the --- lines between its checks, the published version is left as it is" do
    Ai::PromptSnapshot.take(prompt_name: "generatechecks", content: @live.sub("checks prompt", "older prompt"), reason: "manual", note: "bez oddeľovačov")
    login_as(@admin)
    visit_playground

    assert_no_text "Líši sa od publikovanej verzie"

    click_on "Snapshoty"
    within(first("#prompt_snapshots li")) { click_on "Porovnať / obnoviť" }
    within(snapshot_dialog) { click_on "Obnoviť tento snapshot" }

    assert_field "Úvod", with: "older prompt\n\n---"
    click_on "Rozdiel"
    within("dialog[open]") do
      assert_selector ".diff-add", text: "+ older prompt"
      assert_selector ".diff-add", exact_text: "+ ---"
      click_on "Zavrieť"
    end
    click_on "Text"
    assert_field "Prompt", with: written("older prompt\n\n---")

    click_on "Načítať publikovanú"
    within("dialog[open]") { click_on "Načítať bez snapshotu" }

    assert_field "Prompt", with: @live
    assert_no_text "Líši sa od publikovanej verzie"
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

    assert_text "Editor kontrol nerozumie riadku 19 v texte: „Severity: high“. Obnovte iný snapshot alebo načítajte publikovanú verziu."
    assert_no_field "Úvod"
    assert_no_button "Pridať kontrolu"

    publish_checks_prompt("checks prompt without the dictionary")
    visit_playground

    assert_text "Prompt nemá nadpis „## Checks dictionary“, pod ktorým sú kontroly. Obnovte iný snapshot alebo načítajte publikovanú verziu."
  end

  test "only the checks prompt has the checks view" do
    login_as(@admin)
    visit_playground("moderatecomments")

    assert_field "Prompt", with: ai_prompt_snapshots(:moderatecomments_live).content
    assert_no_button "Kontroly", exact: true
    assert_no_button "Text"
  end

  test "admin's publish is refused when another version was published since the page was loaded" do
    login_as(@admin)
    visit_playground
    fill_in "Úvod", with: "my prompt"
    prompt = ai_prompts(:generatechecks)
    prompt.publish!("other admin's prompt", by: users(:two), based_on: prompt.live_snapshot_id)

    click_on "Publikovať…"
    within("dialog[open]") { click_on "Publikovať" }

    assert_text "Prompt nie je publikovaný: medzitým niekto publikoval inú verziu."
    assert_field "Úvod", with: "my prompt"
    assert_text "Líši sa od publikovanej verzie"
    click_on "Rozdiel"
    within("dialog[open]") do
      assert_selector ".diff-del", text: "- other admin's prompt"
      assert_selector ".diff-add", text: "+ my prompt"
    end
    assert_equal "other admin's prompt", Ai::Prompt.raw("generatechecks")
  end

  test "admin switches between the prompts, each with its own test cases" do
    login_as(@admin)
    visit_playground

    assert_selector "article h3", text: ai_prompt_test_cases(:parking).name
    assert_no_selector "article h3", text: ai_prompt_test_cases(:insult).name

    within(".prompt-tabs") { click_on "Moderovanie komentárov" }

    assert_selector "h1", text: "Testovanie promptu: Moderovanie komentárov (moderatecomments)"
    assert_field "Prompt", with: ai_prompt_snapshots(:moderatecomments_live).content
    assert_selector "article h3", text: ai_prompt_test_cases(:insult).name
    assert_no_selector "article h3", text: ai_prompt_test_cases(:parking).name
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
    assert_instance_of Ai::PromptTestCases::CommentModeration, test_case
    assert_equal [ { "comment_text" => "Ďakujeme za rýchlu opravu.", "issue_title" => "", "issue_description" => "" }, [] ], [ test_case.input, test_case.expected ]
    within(test_case(test_case)) { assert_selector "dd", text: "v poriadku" }

    perform_enqueued_jobs(only: Ai::RunPromptTestsJob) do
      click_on "Spustiť všetky testy"

      within(test_case(:insult)) do
        assert_text "✔ Prešiel"
        assert_selector ".flagged", text: "urážlivý: 0,9"
        assert_text "komentár by sa skryl"
      end
      within(test_case(test_case)) { assert_text "✘ Neprešiel" }
      assert_text "Prešlo 1 z 3"
    end
  end

  test "admin adds a suggestions test case with photos and the categories it expects" do
    stub_request(:post, %r{/models/gemini-2\.5-flash:generateContent})
      .to_return(body: file_fixture("webmock/gemini/suggestions-graffiti.json").read, headers: { "Content-Type" => "application/json" })
    login_as(@admin)
    visit_playground("generatesuggestions")

    click_on "Pridať testovací prípad"
    within("dialog[open]") do
      fill_in "Názov testovacieho prípadu", with: "Strom"
      click_on "Uložiť"

      assert_text "Fotky sú povinné. Nahrajte aspoň jednu."

      attach_file "Fotky", file_fixture("graffiti-with-geo.jpg")
      check "Strom"
      click_on "Uložiť"
    end

    assert_selector "article h3", text: "Strom"
    test_case = Ai::PromptTestCase.find_by!(name: "Strom")
    assert_equal [ "Zeleň a životné prostredie / Strom" ], test_case.expected
    assert test_case.photos.attached?

    within(test_case(test_case)) do
      assert_selector "dd.photos img"
      click_on "Spustiť"

      assert_text "✘ Neprešiel"
      assert_text "Poškodená rozvodná skriňa · Mobiliár / rozvodná skriňa / poškodená rozvodná skriňa"
      assert_text "Chýbajú: Zeleň a životné prostredie / Strom"
    end
  end

  test "the playground is not available to users who are not admins" do
    login_as(users(:two))

    visit admin_prompt_path("generatechecks")

    assert_no_selector "h1", text: "Testovanie promptu"
  end

  private

  # runs what the controller does every 5 minutes
  def auto_snapshot
    execute_script <<~JS
      const element = document.querySelector("[data-controller=prompt-playground]")
      Stimulus.getControllerForElementAndIdentifier(element, "prompt-playground").autoSnapshot()
    JS
  end

  # The edited prompt is kept in localStorage, start every test from the published version
  def visit_playground(prompt_name = "generatechecks")
    visit admin_prompt_path(prompt_name)
    execute_script "localStorage.clear()"
    refresh
  end

  # The published checks prompt with the intro, as the checks view writes it: its checks separated by ---.
  def written(intro = "checks prompt\n\n---")
    @live.sub("checks prompt\n\n---", intro).sub("\n\nTitle: Vrak", "\n\n---\n\nTitle: Vrak")
  end

  def publish_checks_prompt(content)
    ai_prompts(:generatechecks).reload.then { it.publish!(content, by: users(:two), based_on: it.live_snapshot_id) }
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

  def snapshots_dialog
    find("dialog[open]", text: "Snapshoty promptu")
  end

  def snapshot_dialog
    find("dialog[open]", text: "Rozdiel oproti aktuálnemu promptu")
  end

  def test_case(name_or_record)
    record = name_or_record.is_a?(Symbol) ? ai_prompt_test_cases(name_or_record) : name_or_record
    find("##{ActionView::RecordIdentifier.dom_id(record)}")
  end
end
