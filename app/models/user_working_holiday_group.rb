# frozen_string_literal: true

class UserWorkingHolidayGroup < ActiveRecord::Base
  # Associations
  belongs_to :user
  belongs_to :working_holiday_group

  # Validations
  # 1ユーザーは1グループにのみ所属可能
  validates :user_id, uniqueness: { message: I18n.t(:error_user_already_in_group) }
end
