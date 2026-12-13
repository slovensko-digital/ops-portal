# What a Gemini model costs, USD per 1M tokens, from config/gemini_prices.yml. The prompt playground shows it next to
# the models and prices the test case runs with it. Production does not look at prices.
module Ai
  class GeminiPrice < Data.define(:input, :output)
    PATH = Rails.root.join("config/gemini_prices.yml")

    # The price of the model on the given day, nil when config/gemini_prices.yml does not list it.
    def self.for(model, on: Date.current)
      periods = Array.wrap(all[model.to_s])
      current = periods.select { _1.fetch("from", Date.new(0)) <= on }.max_by { _1.fetch("from", Date.new(0)) }
      new(input: current["input"].to_f, output: current["output"].to_f) if current
    end

    def self.all
      @all ||= YAML.safe_load_file(PATH, permitted_classes: [ Date ])
    end

    # USD for the tokens of a Gemini::Usage.
    def cost(usage)
      (usage.input_tokens * input + usage.output_tokens * output) / 1_000_000.0
    end
  end
end
