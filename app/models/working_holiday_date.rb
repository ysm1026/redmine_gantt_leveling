# frozen_string_literal: true

class WorkingHolidayDate < ActiveRecord::Base
  # Date types
  DATE_TYPE_WORKING = 'working'  # 稼働日（祝日でも働く日）
  DATE_TYPE_HOLIDAY = 'holiday'  # 休日（平日でも休む日）

  # Associations
  belongs_to :working_holiday_group

  # Validations
  validates :date, presence: true
  validates :date, uniqueness: { scope: :working_holiday_group_id }
  validates :date_type, inclusion: { in: [DATE_TYPE_WORKING, DATE_TYPE_HOLIDAY] }

  # Scopes
  scope :ordered, -> { order(:date) }
  scope :working_days, -> { where(date_type: DATE_TYPE_WORKING) }
  scope :holidays, -> { where(date_type: DATE_TYPE_HOLIDAY) }

  scope :for_user, ->(user) {
    joins(working_holiday_group: :user_working_holiday_groups)
      .where(user_working_holiday_groups: { user_id: user.id })
  }

  scope :in_range, ->(start_date, end_date) {
    where(date: start_date..end_date)
  }

  # Instance methods
  def working_day?
    date_type == DATE_TYPE_WORKING
  end

  def holiday?
    date_type == DATE_TYPE_HOLIDAY
  end

  # Class methods
  class << self
    def working_holiday_dates_for_user(user, start_date, end_date)
      for_user(user).working_days.in_range(start_date, end_date).pluck(:date)
    end

    def holiday_dates_for_user(user, start_date, end_date)
      for_user(user).holidays.in_range(start_date, end_date).pluck(:date)
    end
  end
end
