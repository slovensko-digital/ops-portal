require "test_helper"

class User::AdminFilterTest < ActiveSupport::TestCase
  ALL_USERS = %i[one two non_full_access responsible_subject legacy_citizen].freeze

  test "keeps all users when nothing is filtered and ignores unknown values" do
    assert_users ALL_USERS
    assert_users ALL_USERS, query: "  ", type: "", status: "", banned: ""
    assert_users ALL_USERS, type: "Admin", status: "deleted", banned: "maybe"
  end

  test "finds users by a part of the email, ignoring case" do
    assert_users %i[two], query: "QUEEN.com"
    assert_users %i[one legacy_citizen], query: "@example.org"
  end

  test "finds users by name and responsible subject name, ignoring accents" do
    assert_users %i[one non_full_access], query: "jozef"
    assert_users %i[two], query: "Brián Queen"
    assert_users %i[responsible_subject], query: "mu stare"
  end

  test "treats LIKE wildcards in the query as plain characters" do
    assert_users [], query: "%"
    assert_users [], query: "j_zef"
  end

  test "filters by type, status and the banned flag" do
    users(:two).update_columns(status: User.statuses[:unverified])
    users(:non_full_access).update_columns(banned: true)

    assert_users %i[responsible_subject], type: "User::ResponsibleSubject"
    assert_users %i[two], status: "unverified"
    assert_users %i[non_full_access], banned: "true"
    assert_users ALL_USERS - %i[non_full_access], banned: "false"
    assert_users %i[one], type: "User::Citizen", status: "verified", banned: "false", query: "jozef"
  end

  test "lists the newest users first" do
    users(:legacy_citizen).update_columns(created_at: 1.minute.from_now)

    assert_equal users(:legacy_citizen), User::AdminFilter.new.users.first
  end

  private

  def assert_users(names, **filter)
    assert_equal names.map { users(it) }.sort_by(&:id), User::AdminFilter.new(**filter).users.sort_by(&:id)
  end
end
