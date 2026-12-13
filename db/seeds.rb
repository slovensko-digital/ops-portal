require_relative "seeds/categories"
require_relative "seeds/issue_states"

# start after legacy data
last_id = ActiveRecord::Base.connection.select_value("SELECT last_value FROM issues_id_seq")
if last_id < 300000
  ActiveRecord::Base.connection.execute "ALTER SEQUENCE issues_id_seq RESTART WITH 300000;"
end

# the sample data: local development and the PR preview environments (preview/README.md), which run the production image
if Rails.env.development? || ENV["SEED_SAMPLE_DATA"] == "1"
  # a development and test gem, the production image has it but doesn't load it
  require "faker"

  require_relative "seeds/ai_prompts"
  require_relative "seeds/ai_prompt_test_cases"
  require_relative "seeds/cms_pages"
  require_relative "seeds/districts"
  require_relative "seeds/municipalities"
  require_relative "seeds/responsible_subjects"

  require_relative "seeds/users"
  require_relative "seeds/issues"
  require_relative "seeds/archived_municipalities"
end
