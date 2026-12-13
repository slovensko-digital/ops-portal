require "test_helper"

class ResponsibleSubject::AdminFilterTest < ActiveSupport::TestCase
  ALL = %i[one two archived pro].freeze

  test "keeps all responsible subjects when nothing is filtered and ignores unknown values" do
    assert_responsible_subjects ALL
    assert_responsible_subjects ALL, query: " ", type_id: "", plan: "", state: ""
    assert_responsible_subjects ALL, type_id: "0", plan: "premium", state: "deleted"
  end

  test "finds responsible subjects by a part of the subject name, the name or the email, ignoring case and accents" do
    assert_responsible_subjects %i[one], query: "mu stare"
    assert_responsible_subjects %i[two], query: "vodarenska"
    responsible_subjects(:pro).update_columns(email: "podnety@Malacky.sk")
    assert_responsible_subjects %i[pro], query: "@malacky"
  end

  test "treats LIKE wildcards in the query as plain characters" do
    assert_responsible_subjects [], query: "%"
  end

  test "filters by type, plan and state" do
    assert_responsible_subjects %i[pro], type_id: responsible_subjects_types(:city).id.to_s
    assert_responsible_subjects %i[pro], plan: "pro"
    assert_responsible_subjects %i[one two archived], plan: "basic"
    assert_responsible_subjects %i[archived], state: "archived"
    assert_responsible_subjects %i[two], type_id: responsible_subjects_types(:other).id.to_s, plan: "basic", state: "active"
  end

  private

  def assert_responsible_subjects(names, **filter)
    assert_equal names.map { responsible_subjects(it) }.sort_by(&:id), ResponsibleSubject::AdminFilter.new(**filter).responsible_subjects.sort_by(&:id)
  end
end
