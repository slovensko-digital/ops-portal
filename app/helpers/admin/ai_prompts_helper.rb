# The prompt playground, Admin::AiPromptsController and the controllers under Admin::AiPrompts. Every helper is
# included in every view, so the names start with ai_prompt.
module Admin::AiPromptsHelper
  # The draft as the playground shows it: who saved it and when, who changed it since the last publication.
  # The content only when asked, the page has it otherwise.
  def ai_prompt_draft_state(draft, with_content: true)
    {
      lock_version: draft.lock_version,
      content: (draft.content if with_content),
      by_id: draft.updated_by_id,
      by: draft.updated_by&.name,
      at: (l(draft.saved_at, format: "%-d. %-m. %Y %H:%M") if draft.saved_at),
      editors: draft.editors.map { { id: it.id, name: it.name } }
    }.compact
  end

  # When it was saved and its name.
  def ai_prompt_version_label(version)
    [ l(version.created_at, format: "%-d. %-m. %Y %H:%M"), version.name ].compact.join(" · ")
  end

  # When the version was published, by whom and the note.
  def ai_prompt_publication_label(publication)
    [ l(publication.published_at, format: "%-d. %-m. %Y %H:%M"), publication.published_by&.name, publication.note ].compact_blank.join(" · ")
  end

  # The model names, the production one marked. Its price and retirement are shown under the select, for the
  # model picked (ai-prompt-playground #showModelInfo).
  def ai_prompt_model_options(models)
    options = models.union([ Gemini::DEFAULT_MODEL ]).map do |model|
      price = Ai::GeminiPrice.for(model)
      retires_on = price&.retires_on

      [
        model == Gemini::DEFAULT_MODEL ? "#{model} (produkcia)" : model,
        model,
        { "data-price" => ai_prompt_model_price(price), "data-retirement" => (ai_prompt_model_retirement(retires_on) if retires_on),
          "data-retired" => (true if retires_on&.past?) }
      ]
    end

    options_for_select(options, Gemini::DEFAULT_MODEL)
  end

  def ai_prompt_model_price(price)
    return "Cena neznáma" if price.nil?

    "Vstup #{number_to_currency(price.input, unit: "$")}, výstup #{number_to_currency(price.output, unit: "$")} za 1M tokenov"
  end

  # The day Google retires the model, announced or past.
  def ai_prompt_model_retirement(date)
    "Google ho #{date.past? ? "vyradil" : "vyradí"} #{l(date, format: "%-d. %-m. %Y")}"
  end

  # Costs of a single run are fractions of a cent, so they keep three significant digits.
  def ai_prompt_usd(amount)
    number_to_currency(amount, unit: "$", precision: 3, significant: true, strip_insignificant_zeros: true)
  end

  # A partial of the test case's own folder (generate_checks): its fields, input or output.
  def ai_prompt_test_case_partial(test_case, name)
    "admin/ai_prompts/test_cases/#{test_case.class.name.demodulize.underscore}/#{name}"
  end
end
