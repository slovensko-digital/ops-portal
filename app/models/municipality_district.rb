# == Schema Information
#
# Table name: municipality_districts
#
#  id              :bigint           not null, primary key
#  legacy_id       :integer
#  municipality_id :bigint           not null
#  active          :boolean          default(FALSE), not null
#  aliases         :string           default([]), not null, is an Array
#  archived        :boolean          default(FALSE), not null
#  description     :string
#  genitiv         :string
#  latitude        :float
#  logo            :string
#  lokal           :string
#  longitude       :float
#  name            :string
#  created_at      :datetime         not null
#  updated_at      :datetime         not null
#
class MunicipalityDistrict < ApplicationRecord
  include WithIssuesCount

  belongs_to :municipality
  has_many :streets, dependent: :nullify
  has_many :issues
  has_many :municipality_boundaries
  has_many :responsible_subjects
  has_and_belongs_to_many :users

  scope :archived, -> { where(archived: true) }
  scope :active, -> { where(active: true) }
  scope :with_boundaries, -> { where(id: MunicipalityBoundary.select(:municipality_district_id)) }
  scope :alphabetical, -> { order(Arel.sql("municipality_districts.name COLLATE unicode")) }

  # Its state in the admin: active, archived or inactive.
  def state
    if active?
      "active"
    else
      archived? ? "archived" : "inactive"
    end
  end
end
