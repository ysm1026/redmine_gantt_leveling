# frozen_string_literal: true

class CreateGeneralGroupAndAssignUsers < ActiveRecord::Migration[6.1]
  def up
    # Ensure General group exists
    general = WorkingHolidayGroup.find_or_create_by!(name: 'General')
    puts "Created or found General group (id: #{general.id})"

    # Assign all existing active users to General group
    assigned_count = 0
    User.active.find_each do |user|
      unless UserWorkingHolidayGroup.exists?(user: user, working_holiday_group: general)
        UserWorkingHolidayGroup.create!(user: user, working_holiday_group: general)
        assigned_count += 1
      end
    end

    puts "Assigned #{assigned_count} users to General group"
  end

  def down
    # We don't remove users from General group on rollback
    # as this would be destructive
    puts "Note: User assignments to General group are preserved"
  end
end
