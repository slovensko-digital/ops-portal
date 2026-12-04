require "test_helper"

class Ai::PromptCheckTest < ActiveSupport::TestCase
  PROMPT = Rails.root.join("db/seeds/fixtures/ai_prompt_generatechecks.md").read

  test "splits the checks dictionary of a prompt into the checks, and writes it back" do
    content, checks = Ai::PromptCheck.extract(PROMPT)

    assert content.end_with?("---\n## Checks dictionary\n\n{{ CHECKS }}")
    assert_equal 14, checks.size
    assert_equal({ "title" => "Parkovanie",
                   "info" => "Nesprávne parkovanie sa deje v konkrétnom čase. Aby ho obec mala šancu postihnúť prostredníctvom obecnej polície, " \
                             "mala by sa o tom dozvedieť čo najskôr, a preto priamo.\n \nČo môže urobiť občan?\nObčan môže nesprávne parkovanie " \
                             "nahlásiť priamo obci alebo obecnej polícii. Preposielanie podnetu cez Odkaz pre starostu by mohlo trvať pridlho.",
                   "more_info" => "/podnet-tykajuci-sa-nespravneho-parkovania",
                   "action" => "back",
                   "rules" => "Podnet nahlasuje zle zaparkované auto a nejde o vrak auta." }, checks.first)
    assert_equal [ "Vrak", "Odstránenie vraku je komplikovaný proces a môže trvať dlhšie.", "" ],
                 checks.find { it["title"] == "Vrak" }.values_at("title", "info", "more_info")

    # the one-line Info of Vrak is the only one not in a code block
    vrak_info = "Info: Odstránenie vraku je komplikovaný proces a môže trvať dlhšie."
    assert_equal PROMPT.sub(vrak_info, "Info:\n```\nOdstránenie vraku je komplikovaný proces a môže trvať dlhšie.\n```"),
                 Ai::PromptCheck.expand(content, checks)
  end

  test "does not split a prompt without the dictionary or with a line it does not know" do
    assert_nil Ai::PromptCheck.extract("no checks here")
    assert_nil Ai::PromptCheck.extract("## Checks dictionary\n\nTitle: Vrak\nAction: confirm\nSeverity: high")
    assert_nil Ai::PromptCheck.extract("## Checks dictionary\n\nAction: confirm")
  end

  test "writes several rules as a list and leaves out a missing link" do
    checks = [ { "title" => "Vrak", "info" => "Trvá to.", "more_info" => " ", "action" => "confirm", "rules" => "Vrak vozidla.\n\n  Nie zle zaparkované auto.  " } ]

    assert_equal "Kontroly:\nTitle: Vrak\nInfo:\n```\nTrvá to.\n```\nAction: confirm\nRules:\n- Vrak vozidla.\n- Nie zle zaparkované auto.",
                 Ai::PromptCheck.expand("Kontroly:\n{{ CHECKS }}", checks)
    assert_equal "no placeholder", Ai::PromptCheck.expand("no placeholder", checks)
  end

  test "reads the checks the playground sends, with every field and LF newlines" do
    json = [ { title: "Vrak", info: "a\r\nb", action: "confirm", rules: "r", extra: "dropped" } ].to_json

    assert_equal [ { "title" => "Vrak", "info" => "a\nb", "more_info" => "", "action" => "confirm", "rules" => "r" } ], Ai::PromptCheck.from_param(json)
    assert_equal [], Ai::PromptCheck.from_param(nil)
  end

  test "names what keeps the checks from being published" do
    check = { "title" => "Vrak", "info" => "", "more_info" => "", "action" => "confirm", "rules" => "" }

    assert_empty Ai::PromptCheck.problems("{{ CHECKS }}", [ check ])
    assert_empty Ai::PromptCheck.problems("no checks", [])
    assert_equal [ "Prompt neobsahuje {{ CHECKS }}, kontroly by sa doň nevložili." ], Ai::PromptCheck.problems("no placeholder", [ check ])
    assert_equal [ "Kontrola č. 2 nemá názov.", "Kontrola „Iná“ nemá akciu back ani confirm.", "Kontrola „Vrak“ je tam 2-krát." ],
                 Ai::PromptCheck.problems("{{ CHECKS }}", [ check, check.merge("title" => " "), check.merge("title" => "Iná", "action" => ""), check ])
  end
end
