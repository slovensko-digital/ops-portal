class Gemini
  class Error < StandardError; end

  BASE_URL = "https://generativelanguage.googleapis.com/v1beta"
  # Google retired gemini-2.5-flash on 1. 12. 2026 and has answered its requests with gemini-3.5-flash-lite since.
  DEFAULT_MODEL = "gemini-3.5-flash-lite"
  MODEL_FORMAT = /\A[a-z0-9][a-z0-9.\-]*\z/

  # Models the API lists for generateContent that refuse our requests, as tried on 13. 12. 2026: no JSON mode
  # (speech, music, some image models), the Interactions API or the Computer Use tool only (400), no longer
  # served to new keys (404), or retired and answered by another model (gemini-2.5-flash by DEFAULT_MODEL). The
  # prompt playground does not offer them.
  REFUSING_MODELS = %w[
    antigravity-preview-05-2026 antigravity-preview-09-2026 antigravity-preview-latest
    deep-research-max-preview-04-2026 deep-research-preview-04-2026
    gemini-2.5-computer-use-preview-10-2025 gemini-2.5-flash gemini-2.5-flash-image gemini-2.5-flash-lite
    gemini-2.5-flash-preview-tts gemini-2.5-pro gemini-2.5-pro-preview-tts gemini-3.1-flash-tts-preview
    gemini-3.5-transcribe gemini-3.8-flash-lite-tts gemini-3.8-flash-tts gemini-4-argon gemini-nano-banana-3
    gemini-omni-1.1-flash gemini-omni-1.2-flash gemini-omni-flash-preview gemini-transcribe-1
    lyria-3-clip-preview lyria-3-pro-preview lyria-3.5
  ].freeze

  # Tokens billed for one request. Thinking tokens are billed as output.
  Usage = Data.define(:input_tokens, :output_tokens) do
    def self.from_metadata(metadata)
      return unless metadata.is_a?(Hash)

      new(
        input_tokens: metadata["promptTokenCount"].to_i,
        output_tokens: metadata["candidatesTokenCount"].to_i + metadata["thoughtsTokenCount"].to_i
      )
    end
  end

  Response = Data.define(:result, :usage)

  def self.generate(...)
    request(...).result
  end

  def self.request(messages:, system_prompt:, response_schema: nil, model: DEFAULT_MODEL, timeout: 30)
    raise Error, "Invalid Gemini model #{model.inspect}" unless model.to_s.match?(MODEL_FORMAT)

    res = connection(timeout:).post("models/#{model}:generateContent") do |req|
      body = {
        contents: [
          {
            parts: messages.map { build_message(_1) }
          }
        ],
        system_instruction: { parts: [ { text: system_prompt } ] },
        generationConfig: { responseMimeType: "application/json" }
      }

      body[:generationConfig].merge!(responseSchema: response_schema) if response_schema

      req.body = body.to_json
    end

    if res.status != 200
      Rails.logger.error(res.body.to_s)
      Rollbar.error(res.body.to_s)
      # Google says why, e.g. a model it no longer serves: "This model ... is no longer available to new users."
      message = res.body.dig("error", "message") if res.body.is_a?(Hash)
      raise Error, [ "Gemini API returned status #{res.status}", message ].compact.join(": ")
    end

    text = res.body.dig("candidates", 0, "content", "parts", 0, "text") if res.body.is_a?(Hash)
    raise Error, "Gemini API returned no candidates" if text.blank?

    begin
      result = JSON.parse(text)
    rescue JSON::ParserError => e
      raise Error, "Gemini API returned invalid JSON: #{e.message}"
    end

    Response.new(result:, usage: Usage.from_metadata(res.body["usageMetadata"]))
  end

  # Names of the models that support generateContent, e.g. "gemini-2.5-flash", without REFUSING_MODELS.
  def self.models
    res = connection.get("models", pageSize: 1000)
    raise Error, "Gemini API returned status #{res.status}" if res.status != 200

    res.body.fetch("models", [])
      .select { _1["supportedGenerationMethods"].to_a.include?("generateContent") }
      .map { _1["name"].delete_prefix("models/") }
      .excluding(REFUSING_MODELS)
      .sort
  end

  def self.connection(timeout: 30)
    Faraday.new(
      url: "#{BASE_URL}/",
      params: { key: ENV["GEMINI_API_KEY"] },
      headers: {
        "content-type": "application/json"
      }
    ) do |f|
      f.adapter :patron
      f.response :json
      f.options.timeout = timeout
    end
  end

  def self.build_message(thing)
    case thing
    when String
        { text: thing }
    when ActiveStorage::Attachment
        {
          inline_data: {
            mime_type: thing.blob.content_type,
            data: Base64.strict_encode64(thing.variant(:llm).processed.download)
          }
        }
    else
        raise "Unknown thing"
    end
  end
end
