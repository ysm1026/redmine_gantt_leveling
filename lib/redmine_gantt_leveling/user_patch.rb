# frozen_string_literal: true

module RedmineGanttLeveling
  module UserPatch
    extend ActiveSupport::Concern

    included do
      has_many :user_working_holiday_groups, dependent: :destroy
      has_many :working_holiday_groups, through: :user_working_holiday_groups

      after_create :assign_to_general_working_holiday_group
    end

    private

    def assign_to_general_working_holiday_group
      return unless self.class.table_exists?
      return unless WorkingHolidayGroup.table_exists?

      RedmineGanttLeveling::GeneralGroupManager.assign_user_to_general(self)
    rescue StandardError => e
      Rails.logger.warn "Failed to assign user #{login} to General group: #{e.message}"
    end
  end
end
