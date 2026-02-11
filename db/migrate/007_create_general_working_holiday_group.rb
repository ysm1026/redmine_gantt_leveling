# frozen_string_literal: true

class CreateGeneralWorkingHolidayGroup < ActiveRecord::Migration[6.1]
  def up
    # Create the General group if it doesn't exist
    execute <<-SQL
      INSERT INTO working_holiday_groups (name, description, created_at, updated_at)
      SELECT 'General', 'Default working holiday group for all users', CURRENT_TIMESTAMP, CURRENT_TIMESTAMP
      WHERE NOT EXISTS (SELECT 1 FROM working_holiday_groups WHERE name = 'General')
    SQL

    # Assign General group to all existing users
    execute <<-SQL
      INSERT INTO user_working_holiday_groups (user_id, working_holiday_group_id, created_at)
      SELECT u.id, whg.id, CURRENT_TIMESTAMP
      FROM users u
      CROSS JOIN working_holiday_groups whg
      WHERE whg.name = 'General'
      AND NOT EXISTS (
        SELECT 1 FROM user_working_holiday_groups uwhg
        WHERE uwhg.user_id = u.id AND uwhg.working_holiday_group_id = whg.id
      )
    SQL
  end

  def down
    # Remove General group assignments
    execute <<-SQL
      DELETE FROM user_working_holiday_groups
      WHERE working_holiday_group_id IN (
        SELECT id FROM working_holiday_groups WHERE name = 'General'
      )
    SQL

    # Remove General group
    execute <<-SQL
      DELETE FROM working_holiday_groups WHERE name = 'General'
    SQL
  end
end
