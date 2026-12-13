require "test_helper"

class Ai::GeminiPriceTest < ActiveSupport::TestCase
  test "prices a model for the period the day falls in" do
    assert_equal Ai::GeminiPrice.new(input: 0.30, output: 2.50), Ai::GeminiPrice.for("gemini-2.5-flash")
    assert_equal Ai::GeminiPrice.new(input: 2.00, output: 10.00), Ai::GeminiPrice.for("gemini-4-carbon", on: Date.new(2026, 11, 30))
    assert_equal Ai::GeminiPrice.new(input: 4.00, output: 20.00), Ai::GeminiPrice.for("gemini-4-carbon", on: Date.new(2026, 12, 1))
    assert_nil Ai::GeminiPrice.for("gemini-unknown")
  end

  test "costs the billed tokens, thinking counted as output" do
    usage = Gemini::Usage.new(input_tokens: 2000, output_tokens: 200)

    assert_in_delta 0.0011, Ai::GeminiPrice.new(input: 0.30, output: 2.50).cost(usage)
  end
end
