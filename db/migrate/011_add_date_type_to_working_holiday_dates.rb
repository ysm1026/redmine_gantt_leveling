# frozen_string_literal: true

class AddDateTypeToWorkingHolidayDates < ActiveRecord::Migration[6.1]
  def change
    add_column :working_holiday_dates, :date_type, :string, default: 'working', null: false

    add_index :working_holiday_dates, :date_type
  end
end
