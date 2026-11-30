require "simplecov"

# Shared by test_helper.rb and script/ci/collate_coverage, which merges the coverage of the CI test jobs
SimpleCov.profiles.define "ops" do
  load_profile "rails"
  enable_coverage :branch
  group "Lib", "app/lib"
  group "Misc", "app/misc"
end
