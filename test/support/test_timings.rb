require "json"

# Writes how long the tests of each file took to TEST_TIMINGS_FILE.
# CI collects them so script/ci/system_test_shard can balance the system test jobs by time.
module TestTimings
  class Reporter < Minitest::AbstractReporter
    def initialize(path)
      @path = path
      @seconds = Hash.new(0.0)
    end

    def record(result)
      file, = result.source_location
      @seconds[Pathname(file).relative_path_from(Rails.root).to_s] += result.time if file
    end

    def report
      File.write(@path, JSON.pretty_generate(@seconds.sort.to_h.transform_values { it.round(2) }))
    end
  end

  def self.minitest_plugin_init(_options)
    Minitest.reporter << Reporter.new(ENV["TEST_TIMINGS_FILE"])
  end
end

Minitest.register_plugin TestTimings if ENV["TEST_TIMINGS_FILE"]
