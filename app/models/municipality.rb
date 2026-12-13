# == Schema Information
#
# Table name: municipalities
#
#  id                         :bigint           not null, primary key
#  district_id                :bigint
#  legacy_id                  :integer
#  active                     :boolean          default(FALSE), not null
#  active_on_old_portal       :boolean          default(FALSE), not null
#  aliases                    :string           default([]), not null, is an Array
#  archived                   :boolean          default(FALSE), not null
#  category                   :integer
#  email                      :string
#  handled_by                 :integer
#  has_municipality_districts :boolean          default(FALSE), not null
#  languages                  :string
#  latitude                   :float
#  logo                       :string
#  longitude                  :float
#  municipality_type          :integer
#  name                       :string
#  population                 :integer
#  sub                        :string
#  created_at                 :datetime         not null
#  updated_at                 :datetime         not null
#
class Municipality < ApplicationRecord
  belongs_to :district, optional: true
  has_many :municipality_districts
  has_many :streets
  has_many :issues
  has_many :municipality_boundaries
  has_many :responsible_subjects
  has_and_belongs_to_many :users

  has_many :active_districts, -> { active.alphabetical }, class_name: "MunicipalityDistrict", inverse_of: :municipality

  scope :active, -> { where(active: true) }
  # Municipalities still served by the old portal (odkazprestarostu.sk) are not
  # offered here: issues there cannot be reported on this portal.
  scope :on_new_portal, -> { active.where(active_on_old_portal: false) }
  scope :archived, -> { where(archived: true) }
  scope :with_boundaries, -> { where(id: MunicipalityBoundary.select(:municipality_id)) }
  scope :alphabetical, -> { order(Arel.sql("name COLLATE unicode")) }

  # Its state in the admin: active on this portal, active but still served by the old portal, archived or inactive.
  STATES = %w[active old_portal archived inactive].freeze

  scope :in_state, ->(state) do
    case state
    when "active" then where(active: true, active_on_old_portal: false)
    when "old_portal" then where(active: true, active_on_old_portal: true)
    when "archived" then where(active: false, archived: true)
    when "inactive" then where(active: false, archived: false)
    else all
    end
  end

  # A municipality created in the admin (Admin::MunicipalitiesController#create) needs a name unique in its kraj: the
  # activation (ResponsibleSubjects::MunicipalitySetup) finds it by them. Its aliases are the legacy URL slugs
  # (Legacy::RedirectsController), which find the municipality by one of them, so no other municipality may have one.
  # Its location finds the municipalities whose boundary the activation pairs (ResponsibleSubjects::MunicipalitySetup).
  validates :name, :district, :latitude, :longitude, presence: true, on: :admin
  validate :name_unique_in_district, :aliases_unique, on: :admin

  normalizes :name, with: ->(name) { name.strip }
  normalizes :aliases, with: ->(aliases) { aliases.map { it.to_s.strip }.compact_blank.uniq }

  enum :municipality_type, huge: 2, other: 1
  enum :category, regional_capital: 1, town: 2, village: 3 # TODO Pomenovanie ciselnych hodnot iba podla nasho usudku

  def state
    if active?
      active_on_old_portal? ? "old_portal" : "active"
    else
      archived? ? "archived" : "inactive"
    end
  end

  # "nizna, nizna-tvrdosin" in the admin form
  def aliases_text
    aliases.join(", ")
  end

  def aliases_text=(text)
    self.aliases = text.to_s.split(",")
  end

  def whitelisted_street?(name)
    streets.whitelisted.find_by_name(name).present?
  end

  def self.find_by_coordinates(latitude, longitude, street: nil)
    return [ nil, nil ] if latitude.blank? || longitude.blank?

    district_boundary = MunicipalityBoundary.districts
      .containing_point(latitude, longitude)
      .first

    if district_boundary
      district = district_boundary.municipality_district
      municipality = district.municipality
      return [ municipality, district ] if municipality.active? && district.active?

      if street.present? && municipality.whitelisted_street?(street)
        return [ municipality, district ]
      end

      return [ nil, district ]
    end

    municipality_boundary = MunicipalityBoundary.municipalities
      .containing_point(latitude, longitude)
      .first

    if municipality_boundary
      municipality = municipality_boundary.municipality
      return [ municipality, nil ] if municipality&.active?
    end

    [ nil, nil ]
  end

  private

  def name_unique_in_district
    return if name.blank? || district.nil?

    if Municipality.where(district: district).where.not(id: id).where("lower(name) = lower(?)", name).exists?
      errors.add(:name, :taken)
    end
  end

  def aliases_unique
    taken = Municipality.where.not(id: id).where("aliases && ARRAY[?]::varchar[]", aliases).pluck(:aliases).flatten & aliases
    errors.add(:aliases_text, :aliases_taken, aliases: taken.join(", ")) if taken.any?
  end
end
