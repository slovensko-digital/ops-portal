require "test_helper"

class Ai::GenerateChecksTest < ActiveSupport::TestCase
  INTRO = "checks prompt\n\n---\n## Checks dictionary\n\n"

  test "without_disabled_checks keeps the prompt as it is when no check is disabled" do
    prompt = INTRO + [ check("Parkovanie"), check("Vrak") ].join("\n---\n\n")

    assert_same prompt, Ai::GenerateChecks.without_disabled_checks(prompt)
  end

  test "without_disabled_checks keeps a check without an Enabled line" do
    prompt = INTRO + [ check("Parkovanie").sub("Enabled: true\n\n", ""), check("Vrak", disabled: true) ].join("\n---\n\n")

    assert_equal INTRO + check("Parkovanie").sub("Enabled: true\n\n", ""), Ai::GenerateChecks.without_disabled_checks(prompt)
  end

  test "without_disabled_checks removes a disabled check with its --- line, wherever it is" do
    parking, wreck, digging = check("Parkovanie"), check("Vrak"), check("Rozkopávka")

    assert_equal INTRO + [ wreck, digging ].join("\n---\n\n"),
                 Ai::GenerateChecks.without_disabled_checks(INTRO + [ check("Parkovanie", disabled: true), wreck, digging ].join("\n---\n\n"))
    assert_equal INTRO + [ parking, digging ].join("\n---\n\n"),
                 Ai::GenerateChecks.without_disabled_checks(INTRO + [ parking, check("Vrak", disabled: true), digging ].join("\n---\n\n"))
    assert_equal INTRO + [ parking, wreck ].join("\n---\n\n"),
                 Ai::GenerateChecks.without_disabled_checks(INTRO + [ parking, wreck, check("Rozkopávka", disabled: true) ].join("\n---\n\n"))
  end

  test "without_disabled_checks leaves the heading alone when every check is disabled" do
    prompt = INTRO + [ check("Parkovanie", disabled: true), check("Vrak", disabled: true) ].join("\n---\n\n")

    assert_equal "checks prompt\n\n---\n## Checks dictionary\n", Ai::GenerateChecks.without_disabled_checks(prompt)
  end

  test "without_disabled_checks does not take an Enabled or Title line in the info of a check for a field" do
    info = "Title: Vrak\nEnabled: false"
    prompt = INTRO + [ check("Parkovanie", info:), check("Vrak") ].join("\n---\n\n")

    assert_same prompt, Ai::GenerateChecks.without_disabled_checks(prompt)
  end

  test "without_disabled_checks keeps a prompt without the checks dictionary" do
    prompt = "checks prompt\n\nTitle: Parkovanie\nEnabled: false\n"

    assert_same prompt, Ai::GenerateChecks.without_disabled_checks(prompt)
  end

  test "request sends the prompt without the disabled checks" do
    stub = stub_request(:post, %r{/models/gemini-3\.5-flash-lite:generateContent})
      .with { JSON.parse(it.body).dig("system_instruction", "parts", 0, "text") == INTRO + check("Vrak") }
      .to_return(body: file_fixture("webmock/gemini/checks-parking.json").read, headers: { "Content-Type" => "application/json" })

    Ai::GenerateChecks.request(title: "Auto", description: "Auto na chodníku", address: nil,
                            system_prompt: INTRO + [ check("Parkovanie", disabled: true), check("Vrak") ].join("\n---\n\n"))

    assert_requested stub
  end

  private

  def check(title, disabled: false, info: "Info o #{title}.")
    [ "Title: #{title}", "Enabled: #{!disabled}", "Info:\n```\n#{info}\n```", "Action: back", "Rules:\n- Podnet je o #{title}.\n" ]
      .join("\n\n")
  end
end
