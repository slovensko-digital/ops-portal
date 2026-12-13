require "test_helper"

class Ai::GeminiPriceTest < ActiveSupport::TestCase
  teardown do
    WebMock.reset!
  end

  test "prices a Gemini model from LiteLLM's price list, per 1M tokens, with the day Google retires it" do
    stub_request(:get, Ai::GeminiPrice::SOURCE_URL).to_return(body: file_fixture("webmock/litellm/model_prices.json").read)

    assert_equal Ai::GeminiPrice.new(input: 0.30, output: 2.50, retires_on: Date.new(2026, 12, 1)), Ai::GeminiPrice.for("gemini-2.5-flash")
    assert_equal Ai::GeminiPrice.new(input: 1.25, output: 10.00), Ai::GeminiPrice.for("gemini-2.5-pro")
    # only the Gemini API (gemini/), with both prices
    assert_equal %w[gemini-2.5-flash gemini-2.5-pro gemini-3.1-pro-preview gemini-3.5-flash-lite], Ai::GeminiPrice.all.keys
    assert_nil Ai::GeminiPrice.for("gemini-unknown")
  end

  test "keeps the price of a model whose retirement date it cannot read" do
    stub_request(:get, Ai::GeminiPrice::SOURCE_URL).to_return(
      body: { "gemini/gemini-2.5-flash" => { input_cost_per_token: 3.0e-07, output_cost_per_token: 2.5e-06, deprecation_date: "soon" } }.to_json
    )

    assert_equal Ai::GeminiPrice.new(input: 0.30, output: 2.50), Ai::GeminiPrice.for("gemini-2.5-flash")
  end

  test "knows no price when the list cannot be fetched or read" do
    stub_request(:get, Ai::GeminiPrice::SOURCE_URL).to_return(status: 500)
    assert_nil Ai::GeminiPrice.for("gemini-2.5-flash")

    stub_request(:get, Ai::GeminiPrice::SOURCE_URL).to_return(body: "<html>maintenance</html>")
    assert_nil Ai::GeminiPrice.for("gemini-2.5-flash")

    stub_request(:get, Ai::GeminiPrice::SOURCE_URL).to_return(body: "[]")
    assert_nil Ai::GeminiPrice.for("gemini-2.5-flash")

    stub_request(:get, Ai::GeminiPrice::SOURCE_URL).to_timeout
    assert_nil Ai::GeminiPrice.for("gemini-2.5-flash")
  end

  test "costs the billed tokens, thinking counted as output" do
    usage = Gemini::Usage.new(input_tokens: 2000, output_tokens: 200)

    assert_in_delta 0.0011, Ai::GeminiPrice.new(input: 0.30, output: 2.50).cost(usage)
  end
end
