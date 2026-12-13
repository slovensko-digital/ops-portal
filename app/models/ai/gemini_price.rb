# What a Gemini model costs, USD per 1M tokens. The prompt playground shows it next to the models and prices
# the test case runs with it. Production does not look at prices.
#
# Google publishes no prices in its API, so they come from the public model list of OpenRouter, which resells
# the Gemini API at Google's prices (the Standard tier, Batch is listed apart), cached for a day. It may lag
# behind a change of Google's price list, the playground shows them as an estimate.
module Ai
  class GeminiPrice < Data.define(:input, :output)
    SOURCE_URL = "https://openrouter.ai/api/v1/models"
    CACHE_KEY = "gemini/prices"

    # nil when the list does not have the model or cannot be fetched.
    def self.for(model)
      input, output = all[model.to_s]
      new(input:, output:) if input
    end

    # [input, output] by Gemini model name, e.g. "gemini-2.5-flash", empty when the list cannot be fetched.
    def self.all
      Rails.cache.fetch(CACHE_KEY, expires_in: 1.day) { fetch }
    rescue Faraday::Error, KeyError, ArgumentError, TypeError => e
      Rails.logger.warn("Gemini prices unavailable: #{e.message}")
      {}
    end

    # OpenRouter prices a token, as a string ("0.0000003"), and lists Gemini as google/<model>.
    def self.fetch
      res = Faraday.new { |f| f.response :raise_error; f.response :json, content_type: //; f.options.timeout = 5 }.get(SOURCE_URL)

      res.body.fetch("data").filter_map do |model|
        name = model.fetch("id").delete_prefix("google/")
        next if name == model["id"] || name.include?(":")

        pricing = model.fetch("pricing")
        [ name, [ per_million(pricing.fetch("prompt")), per_million(pricing.fetch("completion")) ] ]
      end.to_h
    end

    def self.per_million(per_token)
      (BigDecimal(per_token) * 1_000_000).to_f
    end

    # USD for the tokens of a Gemini::Usage.
    def cost(usage)
      (usage.input_tokens * input + usage.output_tokens * output) / 1_000_000.0
    end
  end
end
