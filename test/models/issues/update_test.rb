require "test_helper"

class Issues::UpdateTest < ActiveSupport::TestCase
  test "confirmed? counts an update published in the old portal as confirmed" do
    update = Issues::Update.new(legacy_id: 123, published: true)
    assert_predicate update, :confirmed?

    update.published = false
    assert_not_predicate update, :confirmed?
  end

  test "confirmed? needs a verification for a new update, even a published one" do
    update = Issues::Update.new(published: true)
    assert_not_predicate update, :confirmed?

    update.verification_status = :approved
    assert_predicate update, :confirmed?
  end
end
