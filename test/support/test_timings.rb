require "json"

# On CI, prints the slowest tests and writes how long the tests of each file took to TEST_TIMINGS_FILE.
# CI collects the file so script/ci/system_test_shard can balance the system test jobs by time.
module TestTimings
  SLOWEST = 10

  class Reporter < Minitest::AbstractReporter
    def initialize(timings_file:, summary_file:)
      @timings_file = timings_file
      @summary_file = summary_file
      @results = []
    end

    def record(result)
      @results << result if result.source_location
    end

    def report
      write_timings if @timings_file
      print_slowest
    end

    private

    def write_timings
      seconds = Hash.new(0.0)
      @results.each { seconds[relative_path(it)] += it.time }
      File.write(@timings_file, JSON.pretty_generate(seconds.sort.to_h.transform_values { it.round(2) }))
    end

    def print_slowest
      slowest = @results.max_by(SLOWEST, &:time)
      return if slowest.empty?

      puts "\n#{slowest.size} slowest tests:"
      slowest.each { puts format("%7.2fs  %s  %s:%d", it.time, it.name, relative_path(it), it.source_location.last) }

      return unless @summary_file

      rows = slowest.map { "| #{format("%.2f", it.time)} s | #{it.name} | `#{relative_path(it)}:#{it.source_location.last}` |" }
      File.write(@summary_file, [ "### #{slowest.size} slowest tests", "", "| Time | Test | File |", "|---:|---|---|", *rows, "" ].join("\n"), mode: "a")
    end

    def relative_path(result)
      Pathname(result.source_location.first).relative_path_from(Rails.root).to_s
    end
  end

  def self.minitest_plugin_init(_options)
    Minitest.reporter << Reporter.new(timings_file: ENV["TEST_TIMINGS_FILE"], summary_file: ENV["GITHUB_STEP_SUMMARY"])
  end
end

Minitest.register_plugin TestTimings if ENV["CI"]
