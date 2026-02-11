# frozen_string_literal: true

module RedmineGanttLeveling
  class GeneralGroupManager
    class << self
      # Ensure the General group exists in the database
      def ensure_general_group_exists
        WorkingHolidayGroup.find_or_create_general
      end

      # Assign all active users to the General group if not already assigned
      def assign_all_users_to_general
        general = ensure_general_group_exists

        # Find users who are not assigned to General group
        assigned_user_ids = UserWorkingHolidayGroup
                            .where(working_holiday_group: general)
                            .pluck(:user_id)

        User.active.where.not(id: assigned_user_ids).find_each do |user|
          assign_user_to_general(user, general)
        end
      end

      # Assign a specific user to the General group
      def assign_user_to_general(user, general = nil)
        general ||= ensure_general_group_exists

        UserWorkingHolidayGroup.find_or_create_by!(
          user: user,
          working_holiday_group: general
        )
      rescue ActiveRecord::RecordNotUnique
        # Already assigned, ignore
      end
    end
  end
end
