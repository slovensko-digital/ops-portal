require "json"

# Writes the time of every test to TEST_TIMINGS_FILE. CI merges the files of its test jobs:
# script/ci/slowest_tests lists the slowest tests, script/ci/update_system_test_timings
# keeps the time of each system test file for script/ci/system_test_shard.
module TestTimings
  class Reporter < Minitest::AbstractReporter
    def initialize(path)
      @path = path
      @tests = []
    end

    def record(result)
      file, line = result.source_location
      return unless file

      @tests << { file: Pathname(file).relative_path_from(Rails.root).to_s, line:, name: result.name, seconds: result.time.round(2) }
    end

    def report
      File.write(@path, JSON.generate(@tests))
    end
  end

  def self.minitest_plugin_init(_options)
    Minitest.reporter << Reporter.new(ENV["TEST_TIMINGS_FILE"])
  end
end

Minitest.register_plugin TestTimings if ENV["TEST_TIMINGS_FILE"]
