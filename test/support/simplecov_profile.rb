require "simplecov"

SimpleCov.profiles.define "ops" do
  load_profile "rails"
  enable_coverage :branch
  group "Lib", "app/lib"
  group "Misc", "app/misc"
end
