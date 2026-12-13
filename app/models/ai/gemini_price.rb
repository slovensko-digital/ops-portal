# What a Gemini model costs, USD per 1M tokens, and the day Google retires it (nil when not announced). The
# prompt playground shows them next to the models and prices the test case runs with it. Production does not
# look at prices.
#
# Google publishes no prices in its API, so they come from LiteLLM's public list of model prices, which keeps
# Google's Standard prices of the Gemini API under gemini/<model>, retired models included. Cached for a day,
# it may lag behind a change of Google's price list: the playground shows the prices as an estimate.
module Ai
  class GeminiPrice < Data.define(:input, :output, :retires_on)
    SOURCE_URL = "https://raw.githubusercontent.com/BerriAI/litellm/main/model_prices_and_context_window.json"
    CACHE_KEY = "gemini/prices/litellm"

    def initialize(input:, output:, retires_on: nil)
      super
    end

    # nil when the list does not have the model or cannot be fetched.
    def self.for(model)
      input, output, retires_on = all[model.to_s]
      new(input:, output:, retires_on: retires_on && Date.iso8601(retires_on)) if input
    end

    # [input, output, retires_on] by Gemini model name, e.g. "gemini-2.5-flash", empty when the list cannot be
    # fetched. Only the Gemini prices are cached, the list has every provider (megabytes).
    def self.all
      Rails.cache.fetch(CACHE_KEY, expires_in: 1.day) { fetch }
    rescue Faraday::Error, ArgumentError => e
      Rails.logger.warn("Gemini prices unavailable: #{e.message}")
      {}
    end

    # The list prices a token, e.g. 3.0e-07, and has a deprecation_date ("2026-12-01") for a model Google retires.
    def self.fetch
      # served as text/plain
      res = Faraday.new { |f| f.response :raise_error; f.response :json, content_type: //; f.options.timeout = 15 }.get(SOURCE_URL)

      raise Faraday::ParsingError, "the price list is not a JSON object" unless res.body.is_a?(Hash)

      res.body.filter_map do |key, model|
        next unless model.is_a?(Hash)

        name = key.delete_prefix("gemini/")
        input, output = model.values_at("input_cost_per_token", "output_cost_per_token")
        next if name == key || name.include?("/") || !input.is_a?(Numeric) || !output.is_a?(Numeric)

        [ name, [ per_million(input), per_million(output), iso_date(model["deprecation_date"]) ] ]
      end.to_h
    end

    def self.per_million(per_token)
      (BigDecimal(per_token.to_s) * 1_000_000).to_f
    end

    # A date the list gives otherwise is left out, the price is kept.
    def self.iso_date(value)
      Date.iso8601(value).iso8601 if value.is_a?(String)
    rescue Date::Error
      nil
    end

    # USD for the tokens of a Gemini::Usage.
    def cost(usage)
      (usage.input_tokens * input + usage.output_tokens * output) / 1_000_000.0
    end
  end
end
