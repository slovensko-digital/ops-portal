# One check of the generatechecks prompt. A snapshot of a prompt with checks keeps them in its
# checks column, the prompt text has {{ CHECKS }} where they go, written as the checks dictionary
# the model reads (see #to_prompt). The playground edits them one by one next to the prompt.
#
# rules: one rule per line, the model decides by them whether the check applies to a problem.
# action: what the wizard does when the check applies, see Issues::Draft#needs_editing? and #confirmable?.
module Ai
  class PromptCheck < Data.define(:title, :info, :more_info, :action, :rules)
    FIELDS = members.map(&:to_s).freeze
    ACTIONS = %w[back confirm].freeze
    PLACEHOLDER = "{{ CHECKS }}"
    DICTIONARY_HEADING = "## Checks dictionary"

    def self.from_h(hash)
      new(**members.index_with { hash[_1.to_s].to_s })
    end

    # The checks sent by the playground, as JSON: [{ "title" => ..., ... }, ...]
    def self.from_param(json)
      JSON.parse(json.presence || "[]").map do |check|
        FIELDS.index_with { check[_1].to_s.gsub("\r\n", "\n") }
      end
    end

    # The content with the checks written in place of {{ CHECKS }}.
    def self.expand(content, checks)
      content.gsub(PLACEHOLDER) { dictionary(checks) }
    end

    def self.dictionary(checks)
      checks.map { from_h(_1).to_prompt }.join("\n\n")
    end

    # What keeps the prompt from being published, in Slovak.
    def self.problems(content, checks)
      list = checks.map { from_h(_1) }
      [
        ("Prompt neobsahuje #{PLACEHOLDER}, kontroly by sa doň nevložili." if list.any? && !content.include?(PLACEHOLDER)),
        *list.each_with_index.filter_map { |check, index| "Kontrola č. #{index + 1} nemá názov." if check.title.blank? },
        *list.filter_map { "Kontrola „#{_1.title}“ nemá akciu back ani confirm." if _1.title.present? && ACTIONS.exclude?(_1.action) },
        *list.map(&:title).compact_blank.tally.filter_map { |title, count| "Kontrola „#{title}“ je tam #{count}-krát." if count > 1 }
      ].compact
    end

    # Splits a prompt with its checks written in it, after "## Checks dictionary", into the prompt
    # with {{ CHECKS }} in their place and the checks. nil when the dictionary is missing or has a
    # line it does not know, so nothing of it is lost.
    def self.extract(content)
      before, heading, dictionary = content.partition(/^#{Regexp.escape(DICTIONARY_HEADING)}[ \t]*$/)
      return if heading.empty?

      checks = parse_dictionary(dictionary)
      [ "#{before}#{heading}\n\n#{PLACEHOLDER}", checks ] if checks
    end

    def self.parse_dictionary(text)
      lines = text.split("\n")
      checks = []

      while (line = lines.shift)
        case line
        when /\A\s*\z/ then next
        when /\ATitle:[ \t]*(.*?)[ \t]*\z/ then checks << FIELDS.index_with("").merge("title" => $1)
        when /\AInfo:[ \t]*\z/
          return unless checks.any? && lines.shift == "```" && (closing = lines.index("```"))

          checks.last["info"] = lines.shift(closing).join("\n")
          lines.shift
        when /\AInfo:[ \t]*(.+?)[ \t]*\z/ then checks.last&.store("info", $1) or return
        when /\AMore Info:[ \t]*(.*?)[ \t]*\z/ then checks.last&.store("more_info", $1) or return
        when /\AAction:[ \t]*(.*?)[ \t]*\z/ then checks.last&.store("action", $1) or return
        when /\ARules:[ \t]*\z/
          return if checks.empty?

          rules = []
          rules << lines.shift.delete_prefix("- ").strip while lines.first&.start_with?("- ")
          checks.last["rules"] = rules.join("\n")
        else return
        end
      end

      checks
    end
    private_class_method :parse_dictionary

    def to_prompt
      [
        "Title: #{title}",
        "Info:\n```\n#{info}\n```",
        ("More Info: #{more_info}" if more_info.present?),
        "Action: #{action}",
        "Rules:",
        *rules.lines.map(&:strip).compact_blank.map { "- #{_1}" }
      ].compact.join("\n")
    end
  end
end
