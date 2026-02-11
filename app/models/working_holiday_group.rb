# frozen_string_literal: true

class WorkingHolidayGroup < ActiveRecord::Base
  GENERAL_GROUP_NAME = 'General'

  # Associations
  has_many :working_holiday_dates, dependent: :destroy
  has_many :user_working_holiday_groups, dependent: :destroy
  has_many :users, through: :user_working_holiday_groups

  # Validations
  validates :name, presence: true, uniqueness: { case_sensitive: false }

  # Callbacks
  before_destroy :prevent_general_group_deletion

  # Scopes
  scope :ordered, -> { order(:name) }

  # Class methods
  class << self
    def find_general
      find_by(name: GENERAL_GROUP_NAME)
    end

    def find_or_create_general
      find_general || create!(name: GENERAL_GROUP_NAME)
    end
  end

  # Instance methods
  def general_group?
    name == GENERAL_GROUP_NAME
  end

  private

  def prevent_general_group_deletion
    if general_group?
      errors.add(:base, I18n.t('error_cannot_delete_general_group'))
      throw(:abort)
    end
  end
end
