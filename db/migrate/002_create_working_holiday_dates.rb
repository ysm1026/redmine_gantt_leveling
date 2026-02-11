# frozen_string_literal: true

class CreateWorkingHolidayDates < ActiveRecord::Migration[6.1]
  def change
    create_table :working_holiday_dates do |t|
      t.references :working_holiday_group, null: false, foreign_key: true
      t.date :date, null: false
      t.string :memo

      t.timestamps
    end

    add_index :working_holiday_dates, [:working_holiday_group_id, :date], unique: true, name: 'idx_working_holiday_dates_group_date'
  end
end
