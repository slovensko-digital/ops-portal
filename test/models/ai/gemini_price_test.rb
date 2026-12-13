require "test_helper"

class Ai::GeminiPriceTest < ActiveSupport::TestCase
  teardown do
    WebMock.reset!
  end

  test "prices a Gemini model from OpenRouter's model list, per 1M tokens, Standard tier" do
    stub_request(:get, Ai::GeminiPrice::SOURCE_URL).to_return(body: file_fixture("webmock/openrouter/models.json").read)

    assert_equal Ai::GeminiPrice.new(input: 0.30, output: 2.50), Ai::GeminiPrice.for("gemini-2.5-flash")
    assert_equal Ai::GeminiPrice.new(input: 1.25, output: 10.00), Ai::GeminiPrice.for("gemini-2.5-pro")
    assert_equal %w[gemini-2.5-pro gemini-2.5-flash], Ai::GeminiPrice.all.keys
    assert_nil Ai::GeminiPrice.for("gemini-unknown")
  end

  test "knows no price when the list cannot be fetched or read" do
    stub_request(:get, Ai::GeminiPrice::SOURCE_URL).to_return(status: 500)
    assert_nil Ai::GeminiPrice.for("gemini-2.5-flash")

    stub_request(:get, Ai::GeminiPrice::SOURCE_URL).to_return(body: "<html>maintenance</html>")
    assert_nil Ai::GeminiPrice.for("gemini-2.5-flash")

    stub_request(:get, Ai::GeminiPrice::SOURCE_URL).to_timeout
    assert_nil Ai::GeminiPrice.for("gemini-2.5-flash")
  end

  test "costs the billed tokens, thinking counted as output" do
    usage = Gemini::Usage.new(input_tokens: 2000, output_tokens: 200)

    assert_in_delta 0.0011, Ai::GeminiPrice.new(input: 0.30, output: 2.50).cost(usage)
  end
end
