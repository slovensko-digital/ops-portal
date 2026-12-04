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

  test "admin runs the saved test cases against an edited prompt and another model" do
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
    assert_field "Prompt", with: @live
    assert_no_text "Líši sa od publikovanej verzie"

    assert_select "Model", selected: "gemini-2.5-flash (produkcia) · 0,30 $ / 2,50 $ za 1M tokenov"

    fill_in "Prompt", with: "edited\nprompt"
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
    assert_text "Líši sa od publikovanej verzie"
    assert_button "Spustiť všetky testy"
    assert_no_selector ".spinner"
    assert_equal [ "edited\nprompt" ] * 2, request_bodies.map { it.dig("system_instruction", "parts", 0, "text") }

    refresh

    assert_field "Prompt", with: "edited\nprompt"
    assert_select "Model", selected: "gemini-2.5-pro · 1,25 $ / 10,00 $ za 1M tokenov"

    click_on "Načítať publikovanú"

    within("dialog[open]") do
      assert_text "Načítať publikovanú verziu?"
      click_on "Zrušiť"
    end

    assert_no_selector "dialog[open]"
    assert_field "Prompt", with: "edited\nprompt"

    click_on "Načítať publikovanú"
    within("dialog[open]") { click_on "Načítať bez snapshotu" }

    assert_no_selector "dialog[open]"
    assert_field "Prompt", with: @live
    assert_no_text "Líši sa od publikovanej verzie"

    click_on "Načítať publikovanú"

    assert_no_selector "dialog[open]"
  end

  test "admin sees the diff from the published prompt only after opening it" do
    login_as(@admin)
    visit_playground

    fill_in "Prompt", with: @live.sub("Title: Vrak", "Title: Autovrak")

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

    fill_in "Prompt", with: "edited prompt"
    click_on "Načítať publikovanú"
    within("dialog[open]") { click_on "Uložiť snapshot a načítať" }

    assert_field "Prompt", with: @live
    click_on "Snapshoty"
    within("#prompt_snapshots") { assert_text "pred načítaním publikovanej verzie · Jozef Mokry" }
    assert_equal [ "edited prompt", "live_reload" ], Ai::PromptSnapshot.last.then { [ it.content, it.reason ] }
  end

  test "admin creates a snapshot and goes back to it after trying another prompt" do
    login_as(@admin)
    visit_playground

    fill_in "Prompt", with: "prompt v1\nTitle: Vrak"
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

    fill_in "Prompt", with: "prompt v1\nTitle: Autovrak"
    click_on "Snapshoty"
    within(first("#prompt_snapshots li")) { click_on "Porovnať / obnoviť" }

    within(snapshot_dialog) do
      assert_text "pred úpravou vraku"
      assert_selector ".diff-del", text: "- Title: Autovrak"
      assert_selector ".diff-add", text: "+ Title: Vrak"
      assert_text "Aktuálny prompt sa pred obnovením uloží ako snapshot."
      click_on "Obnoviť tento snapshot"
    end

    assert_no_selector "dialog[open]"
    assert_field "Prompt", with: "prompt v1\nTitle: Vrak"
    assert_equal [ "prompt v1\nTitle: Autovrak", "revert" ], Ai::PromptSnapshot.last.then { [ it.content, it.reason ] }

    click_on "Snapshoty"
    within("#prompt_snapshots") { assert_text "pred obnovením snapshotu" }
    within(first("#prompt_snapshots li")) { click_on "Porovnať / obnoviť" }

    within(snapshot_dialog) do
      assert_no_text "Aktuálny prompt sa pred obnovením uloží ako snapshot."
      click_on "Zavrieť"
    end
    within(snapshots_dialog) { click_on "Zavrieť" }
    assert_no_selector "dialog[open]"
    assert_field "Prompt", with: "prompt v1\nTitle: Vrak"
  end

  test "an edited prompt is saved as a snapshot automatically once" do
    login_as(@admin)
    visit_playground

    auto_snapshot
    assert_equal 0, Ai::PromptSnapshot.where(reason: "auto").count

    fill_in "Prompt", with: "edited prompt"
    auto_snapshot

    click_on "Snapshoty"
    within("#prompt_snapshots") { assert_text "automaticky" }
    assert_equal [ "edited prompt", "auto" ], Ai::PromptSnapshot.last.then { [ it.content, it.reason ] }

    auto_snapshot
    sleep 0.5

    assert_equal 1, Ai::PromptSnapshot.where(reason: "auto").count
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

    fill_in "Prompt", with: @live.sub("Title: Vrak", "Title: Autovrak")
    click_on "Publikovať…"
    within("dialog[open]") do
      assert_selector ".diff-del", text: "- Title: Vrak"
      assert_selector ".diff-add", text: "+ Title: Autovrak"
      fill_in "Poznámka (nepovinné)", with: "premenovaný vrak"
      click_on "Publikovať"
    end

    assert_text "Prompt je publikovaný, produkcia ho posiela od teraz."
    assert_field "Prompt", with: @live.sub("Title: Vrak", "Title: Autovrak")
    assert_no_text "Líši sa od publikovanej verzie"
    assert_text "Publikovaná verzia: #{I18n.l(Time.current, format: "%-d. %-m. %Y")}"
    assert_text "Jozef Mokry · premenovaný vrak"
    click_on "Snapshoty"
    within(first("#prompt_snapshots li")) do
      assert_text "Publikovaná"
      assert_text "pri publikovaní · Jozef Mokry"
    end
    assert_equal @live.sub("Title: Vrak", "Title: Autovrak"), Ai::Prompt.raw("generatechecks")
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

    click_on "Spustiť všetky testy"

    within(test_case(:insult)) do
      assert_text "✔ Prešiel"
      assert_selector ".flagged", text: "urážlivý: 0,9"
      assert_text "komentár by sa skryl"
    end
    within(test_case(test_case)) { assert_text "✘ Neprešiel" }
    assert_text "Prešlo 1 z 3"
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
