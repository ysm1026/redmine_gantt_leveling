# frozen_string_literal: true

class CreateUserWorkingHolidayGroups < ActiveRecord::Migration[6.1]
  def change
    create_table :user_working_holiday_groups do |t|
      t.integer :user_id, null: false
      t.integer :working_holiday_group_id, null: false

      t.datetime :created_at, null: false
    end

    add_index :user_working_holiday_groups, :user_id
    add_index :user_working_holiday_groups, :working_holiday_group_id
    add_index :user_working_holiday_groups, [:user_id, :working_holiday_group_id], unique: true, name: 'idx_user_working_holiday_groups_unique'
  end
end
