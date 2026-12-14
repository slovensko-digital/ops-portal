# The number of its issues as issues_count, for the admin lists: one subquery in the list's query, not a count per row.
module WithIssuesCount
  extend ActiveSupport::Concern

  included do
    scope :with_issues_count, -> do
      foreign_key = reflect_on_association(:issues).foreign_key
      select(
        "#{quoted_table_name}.*",
        "(SELECT COUNT(*) FROM issues WHERE issues.#{foreign_key} = #{quoted_table_name}.id) AS issues_count"
      )
    end
  end
end
